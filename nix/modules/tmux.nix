{
  config,
  lib,
  pkgs,
  ...
}:
let
  worktreeProjects = {
    tigris = {
      environment = ".codex/environments/tigris.toml";
      nested = true;
    };
  };
  tools = lib.makeBinPath [
    config.programs.tmux.package
    config.programs.fzf.package
  ];
  picker =
    mode:
    pkgs.writeShellScriptBin "tmux-${mode}" ''
      # Match the managed tmux server even in a plain SSH shell. Keep the
      # machine's Git wrappers ahead of the fallback Git executable.
      export PATH="${tools}:$PATH:${config.programs.git.package}/bin"
      export TMUX_WORKTREE_PROJECTS=${lib.escapeShellArg (builtins.toJSON worktreeProjects)}
      exec ${lib.getExe pkgs.python3} ${../tmux.py} ${mode} "$@"
    '';
  twSsh = pkgs.writeShellApplication {
    name = "tw-ssh";
    runtimeInputs = [
      config.programs.tmux.package
      config.programs.fzf.package
      pkgs.coreutils
    ];
    text = builtins.readFile ../tw-ssh.sh;
  };
in
{
  home.packages = [ twSsh ] ++ map picker [
    "sessionizer"
    "worktrees"
  ];

  programs.fish.shellAliases = {
    th = "tw-ssh --local";
    ts = "tw-ssh";
  };

  programs.tmux = {
    enable = true;
    sensibleOnTop = false;
    escapeTime = 1;
    keyMode = "vi";
    mouse = true;
    prefix = "C-a";
    terminal = "xterm-256color";
    shell = lib.getExe config.programs.fish.package;
    plugins = [
      {
        plugin = pkgs.tmuxPlugins.dracula;
        extraConfig = ''
          set -g @dracula-show-powerline true
          set -g @dracula-show-flags true
          set -g @dracula-show-left-icon session
          set -g @dracula-plugins "none"
          set -g status-position top
        '';
      }
      {
        plugin = pkgs.tmuxPlugins.yank;
        extraConfig = "set -g @yank_selection_mouse 'clipboard'";
      }
    ];
    # Show the tmux server's hostname in place of Dracula's status widgets.
    extraConfig = ''
      set -g status-right '#[fg=#bd93f9,bg=#44475a]#[fg=#282a36,bg=#bd93f9] #h '
    '';
  };
  home.file.".tmux.conf".text = config.xdg.configFile."tmux/tmux.conf".text;
  xdg.configFile."tmux/tmux.conf" = {
    enable = false;
    # HM's extraConfig runs after plugins. Preserve the old ordering instead:
    # generated defaults (500), personal settings (900), then plugins (1000).
    text = lib.mkOrder 900 (builtins.readFile ../../tmux.conf);
  };
}
