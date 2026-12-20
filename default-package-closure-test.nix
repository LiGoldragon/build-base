context:
let
  inherit (context) pkgs;
  inherit (pkgs) lib;
  fixture = import ./workspace.nix context {
    cargoNix = ./tests/default-package-closure/Cargo.nix;
  };
  join = fixture.packages.default;
  # The manifest enables a static dependency without adding the marked
  # package itself to the join. The workspace's own check must detect it.
  rejected = pkgs.testers.testBuildFailure' {
    drv = fixture.checks.default-package-closure;
    expectedBuilderExitCode = 1;
    expectedBuilderLogEntries = [
      "Test-only workspace members: closure-fixture"
      "packages.default build closure reaches test-only workspace members:"
      "closure-consumer -> closure-fixture"
    ];
  };
in
assert lib.assertMsg (
  !(lib.elem (toString fixture.packages.closure-fixture) (map toString join.paths))
) "the marked fixture is present in the default package join";
assert lib.assertMsg (fixture.productionLeaks == {
  closure-consumer = [ "closure-fixture" ];
}) "the fixture build closure did not report the expected leak by root";
pkgs.linkFarm "default-package-closure-properties" {
  cargo-nix = fixture.checks.cargo-nix;
  buildable = join;
  check-refuses = rejected;
}
