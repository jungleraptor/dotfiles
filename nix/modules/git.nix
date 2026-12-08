{ config, pkgs, ... }:
{
  # Install the CLI without managing ~/.config/gh or changing authentication.
  home.packages = [ pkgs.gh ];
  programs.git = {
    enable = true;
    lfs.enable = true;
    # Keep tmux-worktrees checkouts out of the parent repository's status.
    ignores = [ "/.worktrees/" ];
    settings = {
      user = {
        name = "Isaac Torres";
        email = "isaac@isaactorz.dev";
      };
      core.editor = "nvim";
      init.defaultBranch = "main";
    };
    includes = [
      {
        condition = "gitdir:~/Perforce/";
        path = "~/.gitconfig.nv";
      }
      { path = "~/.gitconfig.local"; }
    ];
  };
  # Manage ~/.gitconfig directly so an existing file cannot override these settings.
  home.file.".gitconfig".text = config.xdg.configFile."git/config".text;
  xdg.configFile."git/config".enable = false;
}
