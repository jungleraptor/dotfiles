{
  config,
  lib,
  pkgs,
  ...
}:
{
  imports = [
    ../modules/nix-brix.nix
    ../modules/ncps-brix.nix
  ];
  home.username = "root";
  home.homeDirectory = "/root";
  # /root/code survives pod recreation; the default /dev/shm store does not.
  dotfiles.buildkite.credentialStorePath = "/root/code/.buildkite/credentials.json";

  xdg.dataHome = "/root/code/.local/share";

  home.file.".codex/AGENTS.md".source = ../../codex/AGENTS.md;

  # Bare SSH commands can start Neovim without the session variables that
  # point it to Home Manager's plugin directory. Honor explicit overrides.
  programs.neovim.extraWrapperArgs = [
    "--set-default"
    "XDG_DATA_HOME"
    config.xdg.dataHome
  ];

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

  # The Brix container runs without systemd.
  systemd.user.enable = false;
  xdg.configFile."clangd/config.yaml".source = ../../clangd.yaml;
  programs.fish.shellInit = ''
    # Nix initialization prepends its profiles. Restore the OpenAI Git/GitHub
    # wrappers ahead of them when installed, matching the Brix login environment.
    fish_add_path --global --path --move /opt/openai/og/bin /opt/openai/native/bin

    if test -d /usr/local/cuda/bin
      fish_add_path --path --append /usr/local/cuda/bin
    end
  '';
}
