{
  description = "Nix package for Felix Rieseberg's Clippy desktop assistant";

  inputs.nixpkgs.url = "github:NixOS/nixpkgs/nixos-unstable";
  # Keep llama.cpp's compiler and ROCm closure stable across routine updates
  # to the package set used for Clippy itself.
  inputs.llama-nixpkgs.url = "github:NixOS/nixpkgs/2786a2a72088ecf32aea5b3ec52099e6a7cff78f";
  inputs.clippy-src.url = "github:phantomeniasll/clippy";
  inputs.clippy-src.flake = false;

  outputs = { nixpkgs, llama-nixpkgs, clippy-src, ... }:
    let
      supportedSystems = [ "x86_64-linux" ];
      forAllSystems = nixpkgs.lib.genAttrs supportedSystems;
    in
    {
      packages = forAllSystems (system:
        let
          pkgs = nixpkgs.legacyPackages.${system};
          llamaPkgs = llama-nixpkgs.legacyPackages.${system};
          # Built from the pinned llama package set so routine nixpkgs updates
          # do not trigger another multi-hour ROCm compile.
          llama-cpp = llamaPkgs.callPackage ./llama-cpp.nix { };
          clippy = pkgs.callPackage ./package.nix {
            clippySrc = clippy-src;
            llamaCpp = llama-cpp;
          };
        in
        {
          inherit clippy llama-cpp;
          default = clippy;
        });
    };
}
