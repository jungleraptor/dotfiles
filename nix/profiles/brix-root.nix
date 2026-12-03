{
  config,
  lib,
  pkgs,
  ...
}:
{
  imports = [
    ../platforms/linux.nix
    ../modules/nix-brix.nix
    ../modules/ncps-brix.nix
  ];
  home.username = "root";
  home.homeDirectory = "/root";
  # /root/code survives pod recreation; the default /dev/shm store does not.
  dotfiles.buildkite.credentialStorePath = "/root/code/.buildkite/credentials.json";

  xdg.dataHome = "/root/code/.local/share";

  # Fish resolves its data directory before reading config.fish, including
  # Home Manager's session variables. Set XDG_DATA_HOME before it starts.
  programs.fish.package = pkgs.symlinkJoin {
    name = "fish-persistent-data";
    paths = [ pkgs.fish ];
    nativeBuildInputs = [ pkgs.makeWrapper ];
    postBuild = ''
      wrapProgram "$out/bin/fish" \
        --set XDG_DATA_HOME ${lib.escapeShellArg config.xdg.dataHome}
    '';
    meta.mainProgram = "fish";
  };
}
