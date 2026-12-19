{ pkgs }:
let
  lib = pkgs.lib;
  marker = "test-only";
in
{
  declared =
    memberName: manifest:
    let
      metadata = manifest.package.metadata.build-base or { };
      warn = issue: lib.warn "build-base: ${memberName}: ${issue}";
      value = metadata.${marker} or false;
      marked =
        if builtins.isBool value then value else warn "${marker} must be a Boolean; ignoring it" false;
      unknownKeys = lib.attrNames (removeAttrs metadata [ marker ]);
    in
    if builtins.isAttrs metadata then
      lib.foldr (key: warn "unknown key ${key} under package.metadata.build-base") marked unknownKeys
    else
      warn "package.metadata.build-base must be a table; ignoring it" false;

  check =
    {
      defaultPackage,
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
      builds = builtins.genericClosure {
        startSet = map item (lib.attrValues memberPackages ++ lib.attrValues testOnlyLibraries);
        operator =
          { package, ... }: map item ((package.dependencies or [ ]) ++ (package.buildDependencies or [ ]));
      };
      isTestOnly =
        { package, ... }:
        testOnlyLibraries ? ${package.crateName}
        && toString package.src == toString testOnlyLibraries.${package.crateName}.src;
      outputs =
        { package, ... }:
        map (output: builtins.unsafeDiscardStringContext package.${output}.outPath) package.outputs;
      forbiddenPaths = lib.concatLines (lib.concatMap outputs (lib.filter isTestOnly builds));
      # A joined input can be empty and so leave no link or reference in the
      # output. It still belongs to the package join.
      closure = pkgs.closureInfo { rootPaths = [ defaultPackage ] ++ defaultPackage.paths; };
      hasTestOnlyMembers = testOnlyLibraries != { };
    in
    pkgs.runCommand "check-default-package-closure"
      (lib.optionalAttrs hasTestOnlyMembers {
        inherit forbiddenPaths;
        passAsFile = [ "forbiddenPaths" ];
      })
      (
        lib.optionalString hasTestOnlyMembers ''
          export LC_ALL=C
          sort -u "${closure}/store-paths" > closure-paths
          sort -u "$forbiddenPathsPath" > forbidden-paths
          comm -12 closure-paths forbidden-paths > leaked
          if [ -s leaked ]; then
            echo "packages.default contains outputs of test-only workspace members:" >&2
            cat leaked >&2
            exit 1
          fi
        ''
        + ''touch "$out"''
      );
}
