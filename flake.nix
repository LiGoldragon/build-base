{
  description = "The build base: one nixpkgs, one Rust toolchain and one set of crate overrides for every repository.";

  inputs = {
    nixpkgs.url = "github:LiGoldragon/nixpkgs";
    fenix.url = "github:nix-community/fenix";
    fenix.inputs.nixpkgs.follows = "nixpkgs";
  };

  outputs =
    { nixpkgs, fenix, ... }:
    let
      lib = nixpkgs.lib;
      systems = [ "x86_64-linux" "aarch64-linux" ];

      # Everything a repository builds with on one system.
      context =
        system:
        let
          pkgs = import nixpkgs { inherit system; };
          toolchain = fenix.packages.${system}.stable.withComponents [
            "cargo"
            "rustc"
            "rustfmt"
            "clippy"
            "rust-src"
          ];
          built = {
            inherit pkgs toolchain;
            # Native inputs a crate needs to build. Extend here, never in a
            # repository, so every repository hashes the crate the same.
            crateOverrides = pkgs.defaultCrateOverrides // {
              listener-recording = _: {
                nativeBuildInputs = [ pkgs.pkg-config ];
                buildInputs = [ pkgs.libpulseaudio pkgs.libopus pkgs.libogg ];
              };
            };
            # The one crate2nix every repository generates its Cargo.nix with.
            # crate2nix 0.15.0, which reads a git crate's hash under its own
            # revision alone (crate2nix-git-hash-by-rev.patch).
            crate2nix = pkgs.crate2nix.overrideAttrs (old: {
              patches = (old.patches or [ ]) ++ [ ./crate2nix-git-hash-by-rev.patch ];
            });
            buildRustCrateForPkgs =
              p:
              p.buildRustCrate.override {
                rustc = toolchain;
                cargo = toolchain;
              };
          };
        in
        built
        // {
          # The check that a committed Cargo.nix is what this crate2nix
          # generates from its Cargo workspace (cargo-nix.nix), for a Cargo.nix
          # kept apart from the workspace it was generated from:
          #   cargoNixCheck { source = <workspace>; cargoNix = ./Cargo.nix;
          #                   crateHashes = ./crate-hashes.json; }
          cargoNixCheck = import ./cargo-nix.nix built;
        };

      contexts = lib.genAttrs systems context;
      forSystems = function: lib.genAttrs systems (system: function contexts.${system});
      # One system's workspace: { packages; tests; checks; devShell; binaries;
      # libraryMembers; productionLeaks; closureDiagnostics; checkDefaultClosure;
      # workspace; buildRustCrateForPkgsFor; }.
      workspace = lib.genAttrs systems (system: import ./workspace.nix contexts.${system});
    in
    {
      lib = {
        inherit systems contexts forSystems workspace;
        # For workspaceOutputs and lib.workspace.<system> usage, see README.md.
        workspaceOutputs =
          arguments:
          let
            workspaces = lib.mapAttrs (_: forSystem: forSystem arguments) workspace;
          in
          {
            packages = lib.mapAttrs (_: workspace: workspace.packages) workspaces;
            checks = lib.mapAttrs (_: workspace: workspace.checks) workspaces;
            devShells = lib.mapAttrs (_: workspace: { default = workspace.devShell; }) workspaces;
          };
      };

      # The base's own checks.
      checks = lib.genAttrs systems (system: {
        crate2nix-git-hash = import ./crate2nix-git-hash.nix contexts.${system};
        crate-default-features = import ./crate-default-features-test.nix contexts.${system};
        default-package-closure = import ./default-package-closure-test.nix contexts.${system};
      });

      packages = lib.genAttrs systems (system: {
        toolchain = contexts.${system}.toolchain;
        crate2nix = contexts.${system}.crate2nix;
      });
    };
}
