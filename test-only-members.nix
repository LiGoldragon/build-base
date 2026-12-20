{ pkgs }:
let
  lib = pkgs.lib;
  table = "build-base";
  metadataPath = "package.metadata.${table}";
  marker = "test-only";
in
{
  declared =
    memberName: manifest:
    let
      metadata = manifest.package.metadata.${table} or { };
      warn = issue: lib.warn "build-base: ${memberName}: ${issue}";
      value = metadata.${marker} or false;
      marked =
        if builtins.isBool value then
          value
        else
          warn "${metadataPath}.${marker} must be a Boolean; ignoring it" false;
      unknownKeys = lib.attrNames (removeAttrs metadata [ marker ]);
    in
    if builtins.isAttrs metadata then
      lib.foldr (key: warn "unknown key ${key} under ${metadataPath}") marked unknownKeys
    else
      warn "${metadataPath} must be a table; ignoring it" false;

  forWorkspace =
    {
      memberPackages,
      testOnlyLibraries,
    }:
    let
      # Match actual crate outputs by source, not by a store-path name.
      # An enabled dependency can build a member with other features than
      # its individual package, so include the resolved dependency builds.
      item = package: {
        key = package.drvPath;
        inherit package;
      };
      builds =
        roots:
        builtins.genericClosure {
          startSet = map item roots;
          operator =
            { package, ... }:
            map item ((package.dependencies or [ ]) ++ (package.buildDependencies or [ ]));
        };
      isTestOnly =
        { package, ... }:
        testOnlyLibraries ? ${package.crateName}
        && toString package.src == toString testOnlyLibraries.${package.crateName}.src;
      outputs =
        { package, ... }:
        map (output: builtins.unsafeDiscardStringContext package.${output}.outPath) package.outputs;
      markedMembers = lib.attrNames testOnlyLibraries;
      hasTestOnlyMembers = markedMembers != [ ];
      unmarkedPackages = removeAttrs memberPackages markedMembers;
      reachedMarkedBuilds = roots: lib.filter isTestOnly (builds roots);
      # A statically linked library can leave no reference in the store
      # closure. Keep each production root's reached marked crates for the gate.
      productionLeaks =
        if hasTestOnlyMembers then
          lib.filterAttrs (_: crates: crates != [ ]) (
            lib.mapAttrs (
              _: package:
              lib.unique (map (build: build.package.crateName) (reachedMarkedBuilds [ package ]))
            ) unmarkedPackages
          )
        else
          { };
      forbiddenPaths = lib.concatLines (
        lib.concatMap outputs (
          reachedMarkedBuilds (lib.attrValues memberPackages ++ lib.attrValues testOnlyLibraries)
        )
      );
      markedMemberList = if hasTestOnlyMembers then lib.concatStringsSep ", " markedMembers else "(none)";
      closureDiagnostics = {
        markedMembers = "Test-only workspace members: ${markedMemberList}";
        buildLeakHeader = "packages.default build closure reaches test-only workspace members:";
        buildLeakLines = lib.concatLists (
          lib.mapAttrsToList (root: map (crate: "${root} -> ${crate}")) productionLeaks
        );
        storeLeakHeader = "packages.default contains outputs of test-only workspace members:";
      };
      inherit (closureDiagnostics) buildLeakLines;
    in
    {
      inherit closureDiagnostics productionLeaks;
      productionPackages = unmarkedPackages;

      checkDefaultClosure =
        defaultPackage:
        let
          # A joined input can be empty and so leave no link or reference in
          # the output. It still belongs to the package join.
          closure = pkgs.closureInfo { rootPaths = [ defaultPackage ] ++ defaultPackage.paths; };
        in
        pkgs.runCommand "check-default-package-closure"
          (lib.optionalAttrs hasTestOnlyMembers {
            inherit forbiddenPaths;
            passAsFile = [ "forbiddenPaths" ];
          })
          (
            ''
              echo ${lib.escapeShellArg closureDiagnostics.markedMembers}
            ''
            + lib.optionalString (buildLeakLines != [ ]) ''
              echo "${closureDiagnostics.buildLeakHeader}" >&2
              printf '%s\n' ${lib.escapeShellArgs buildLeakLines} >&2
            ''
            + lib.optionalString hasTestOnlyMembers ''
              export LC_ALL=C
              sort -u "${closure}/store-paths" > closure-paths
              sort -u "$forbiddenPathsPath" > forbidden-paths
              comm -12 closure-paths forbidden-paths > leaked
              if [ -s leaked ]; then
                echo "${closureDiagnostics.storeLeakHeader}" >&2
                cat leaked >&2
                exit 1
              fi
            ''
            + (if buildLeakLines == [ ] then ''touch "$out"'' else ''exit 1'')
          );
    };
}
