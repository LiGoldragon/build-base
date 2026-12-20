context:
let
  inherit (context) pkgs;
  inherit (pkgs) lib;
  fixture = import ./workspace.nix context {
    cargoNix = ./tests/default-package-closure/Cargo.nix;
  };
  default = fixture.packages.default;
  memberPackages = removeAttrs fixture.packages [ "default" ];
  testOnlyLibraries = {
    closure-fixture = fixture.libraryMembers.closure-fixture.build;
  };
  testOnly = import ./test-only-members.nix { inherit pkgs; };
  packageClosure = testOnly.forWorkspace { inherit memberPackages testOnlyLibraries; };
  # The empty fixture package would contribute no link to the join. It
  # still must be found as an input to that join.
  leaked = default.overrideAttrs (old: {
    paths = old.paths ++ [ memberPackages.closure-fixture ];
  });
  rejectedStore = pkgs.testers.testBuildFailure' {
    drv = packageClosure.checkDefaultClosure leaked;
    expectedBuilderExitCode = 1;
    expectedBuilderLogEntries = [
      "Test-only workspace members: closure-fixture"
      "packages.default contains outputs of test-only workspace members:"
      memberPackages.closure-fixture.outPath
    ];
  };
  withStaticLeak = testOnly.forWorkspace {
    inherit testOnlyLibraries;
    memberPackages = memberPackages // {
      closure-consumer = fixture.binaries "closure-consumer" [ "link-fixture" ];
    };
  };
in
assert lib.assertMsg (
  !(builtins.tryEval withStaticLeak.productionPackages).success
) "a production package with a statically linked test-only dependency was accepted";
pkgs.linkFarm "default-package-closure-properties" {
  cargo-nix = fixture.checks.cargo-nix;
  clean = fixture.checks.default-package-closure;
  rejected-store = rejectedStore;
}
