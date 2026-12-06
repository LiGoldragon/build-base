# Every crate built as the Cargo.nix resolves it, handed its features with
# `default` normalized (crate-default-features.nix), so the same effective
# features are one derivation. The Cargo.nix is imported with the result:
#   generated = import cargoNix { buildRustCrateForPkgs = crate-builds { inherit generated; buildRustCrateForPkgs = …; }; };
context:
{ generated, buildRustCrateForPkgs }:
let
  inherit (context) pkgs;
  lib = pkgs.lib;

  declared = lib.listToAttrs (
    map (crate: lib.nameValuePair "${crate.crateName} ${crate.version}" (crate.features or { })) (
      lib.attrValues generated.internal.crates
    )
  );
  defaults = import ./crate-default-features.nix { inherit lib; };
  normalized =
    attributes:
    attributes
    // {
      features = defaults.normalized (declared."${attributes.crateName} ${attributes.version}" or { }) (
        attributes.features or [ ]
      );
    };
  # The builder handing every crate its normalized features.
  normalizing = build: {
    __functor = _: attributes: build (normalized attributes);
    override = arguments: normalizing (build.override arguments);
  };
in
p: normalizing (buildRustCrateForPkgs p)
