{ lib, pkgs, ... }:
let
  codexAlpha = pkgs.writeShellScriptBin "codex" ''
    cli="/Applications/ChatGPT (Alpha).app/Contents/Resources/codex-cli/CodexCLI.app/Contents/MacOS/codex"
    if [[ ! -x "$cli" ]]; then
      echo "codex: ChatGPT Alpha's bundled CLI was not found at $cli" >&2
      exit 1
    fi
    exec "$cli" "$@"
  '';
in
{
  imports = [ ../modules/ncps-darwin.nix ];
  home.username = "isaact";
  home.homeDirectory = "/Users/isaact";

  home.packages = lib.mkBefore [
    pkgs.alacritty
    codexAlpha
    pkgs.nerd-fonts.hack
  ];
  # Copy real app bundles so Spotlight can index them. Keep Home Manager's
  # synchronized directory separate from other machine-installed applications.
  targets.darwin.linkApps.enable = false;
  targets.darwin.copyApps = {
    enable = true;
    directory = "/Applications/Home Manager Apps";
  };

  home.file."Library/Preferences/clangd/config.yaml".source = ../../clangd.yaml;
  xdg.configFile."alacritty/alacritty.toml".source = ../../alacritty.toml;

  xdg.configFile."zsh/tw-ssh.zsh".text = ''
    if [[ ":$PATH:" != *":$HOME/.nix-profile/bin:"* ]]; then
      path+=("$HOME/.nix-profile/bin")
    fi
    alias ts=tw-ssh
    alias th='tw-ssh --local'
  '';

  programs.fish.shellAliases.th = "tw-ssh --local";
  programs.fish.shellInit = ''
    # Match the OpenAI login environment without globally activating its venv.
    fish_add_path -gPm \
      "$HOME/.openai/bin" \
      "/Library/Application Support/OpenAI/bin" \
      "$HOME/code/openai/project/dotslash-gen/bin"
    # Prefer Home Manager tools; retain Homebrew for machine-owned packages.
    fish_add_path -gPam /opt/homebrew/bin /opt/homebrew/sbin "$HOME/.cargo/bin"
  '';
}
