{
  description = "harnexus-crew development environment";

  inputs = {
    nixpkgs.url = "github:NixOS/nixpkgs/nixos-unstable";
    moonbit-overlay.url = "github:moonbit-community/moonbit-overlay";
  };

  outputs =
    {
      nixpkgs,
      moonbit-overlay,
      ...
    }:
    let
      # moonbit-overlay publishes toolchain binaries only for these platforms.
      systems = [
        "aarch64-darwin"
        "x86_64-linux"
      ];

      forAllSystems = nixpkgs.lib.genAttrs systems;

      mkPkgs =
        system:
        import nixpkgs {
          inherit system;
          overlays = [ moonbit-overlay.overlays.default ];
        };
    in
    {
      devShells = forAllSystems (
        system:
        let
          pkgs = mkPkgs system;
        in
        {
          default = pkgs.mkShell {
            # The toolchain version is named, not "latest", so a lock update never changes it silently.
            packages = [
              pkgs.moonbit-bin."v0.10.20+65efd5b93+940aa18"
              pkgs.yq-go
              pkgs.python3
              pkgs.sqlite
              pkgs.lefthook
              pkgs.actionlint
              pkgs.llvmPackages_21.clang-tools
            ];
          };
        }
      );

      formatter = forAllSystems (system: (mkPkgs system).nixfmt);
    };
}
