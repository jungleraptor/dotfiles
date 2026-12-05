{
  description = "Isaac's portable Home Manager configuration";

  inputs = {
    nixpkgs.url = "github:NixOS/nixpkgs/nixos-26.05";
    home-manager = {
      url = "github:nix-community/home-manager/release-26.05";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    # Upgrade the Neovim 0.11 / legacy Tree-sitter stack separately.
    nixpkgs-editor.url = "github:NixOS/nixpkgs/nixos-25.11";
  };

  outputs =
    {
      nixpkgs,
      nixpkgs-editor,
      home-manager,
      ...
    }:
    let
      inherit (nixpkgs) lib;
      profiles = {
        aarch64-darwin = "macbook";
        x86_64-linux = "brix-root";
      };
      mkHome =
        system: profile:
        home-manager.lib.homeManagerConfiguration {
          pkgs = nixpkgs.legacyPackages.${system};
          extraSpecialArgs.editorPkgs = nixpkgs-editor.legacyPackages.${system};
          modules = [
            ./home.nix
            ./nix/profiles/${profile}.nix
            {
              xdg.configFile."just/config.just".text = ''
                # Managed by Home Manager; selected by the activated flake profile.
                home_profile := ${builtins.toJSON profile}
              '';
            }
          ];
        };
      homes = lib.mapAttrs' (system: profile: lib.nameValuePair profile (mkHome system profile)) profiles;
    in
    {
      homeConfigurations = homes;
      # Bootstrap the CLI from the same lockfile as the configuration.
      packages = lib.mapAttrs (system: _: {
        home-manager = home-manager.packages.${system}.home-manager;
      }) profiles;
      formatter = lib.mapAttrs (system: _: nixpkgs.legacyPackages.${system}.nixfmt) profiles;
      checks = lib.mapAttrs (
        system: profile:
        import ./nix/checks.nix {
          pkgs = nixpkgs.legacyPackages.${system};
          home = homes.${profile};
        }
      ) profiles;
    };
}
