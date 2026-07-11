{
  description = "munix - a model of Linux, built in Haskell";

  inputs = {
    nixpkgs.url = "github:NixOS/nixpkgs/nixpkgs-unstable";
    flake-parts.url = "github:hercules-ci/flake-parts";
    haskell-flake.url = "github:srid/haskell-flake";
  };

  outputs =
    inputs@{ flake-parts, ... }:
    flake-parts.lib.mkFlake { inherit inputs; } {
      systems = [ "x86_64-linux" ];
      imports = [ inputs.haskell-flake.flakeModule ];

      perSystem =
        { self', pkgs, ... }:
        {
          # haskell-flake auto-discovers ./munux.cabal and builds it.
          haskellProjects.default = {
            basePackages = pkgs.haskell.packages.ghc910;

            devShell = {
              tools = _hp: {
                inherit (pkgs)
                  ormolu
                  hlint
                  ghcid
                  just
                  ;
              };
              hlsCheck.enable = false;
            };
          };

          packages.default = self'.packages.munux;
        };

    };
}
