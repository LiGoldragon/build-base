context:
let
  inherit (context) pkgs;
  inherit (pkgs) lib;
  fixture = import ./workspace.nix context {
    cargoNix = ./tests/default-package-closure/Cargo.nix;
  };
  inherit (fixture) checkDefaultClosure closureDiagnostics productionLeaks;
  join = fixture.packages.default;
  markedPackage = fixture.packages.closure-fixture;
  independentPackage = fixture.packages.closure-independent;
  joinedPaths = map toString join.paths;
  joinWithMarkedPackage = join.overrideAttrs (attributes: {
    paths = attributes.paths ++ [ markedPackage ];
  });
  rejectedClosure =
    drv: expectedEntries:
    pkgs.testers.testBuildFailure' {
      inherit drv;
      expectedBuilderExitCode = 1;
      expectedBuilderLogEntries = [ closureDiagnostics.markedMembers ] ++ expectedEntries;
    };
  # The manifest enables a static dependency without adding the marked
  # package itself to the join. The workspace's own check must detect it.
  rejectedBuild = rejectedClosure fixture.checks.default-package-closure (
    [ closureDiagnostics.buildLeakHeader ] ++ closureDiagnostics.buildLeakLines
  );
  # The graph leak alone cannot satisfy this proof: require the store report
  # and the exact output added to the join.
  rejectedStore = rejectedClosure (checkDefaultClosure joinWithMarkedPackage) [
    closureDiagnostics.storeLeakHeader
    (builtins.unsafeDiscardStringContext markedPackage.outPath)
  ];
in
assert lib.assertMsg (
  !(lib.elem (toString markedPackage) joinedPaths)
) "the marked fixture is present in the default package join";
assert lib.assertMsg (lib.elem (toString independentPackage) joinedPaths)
  "the independent member is missing from the default package join";
assert lib.assertMsg (
  productionLeaks == {
    closure-consumer = [ markedPackage.crateName ];
  }
) "the fixture build closure did not report the expected leak by root";
pkgs.linkFarm "default-package-closure-properties" {
  cargo-nix = fixture.checks.cargo-nix;
  buildable = join;
  check-refuses-build-leak = rejectedBuild;
  check-refuses-store-leak = rejectedStore;
}
