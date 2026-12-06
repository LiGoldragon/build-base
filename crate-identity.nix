# What a crate is, read from an imported Cargo.nix.
#
# crate2nix writes each kind of crate apart: a registry crate carries the
# registry's `sha256`, a git crate a `pkgs.fetchgit` src, which carries its
# full `rev`, and a workspace member, a path source, a local src without one.
{ lib }:
rec {
  isRegistry = crate: crate ? sha256;
  isGit = crate: crate ? src && crate.src ? rev;
  held = crate: isRegistry crate || isGit crate;
}
