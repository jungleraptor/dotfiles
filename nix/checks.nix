{ pkgs, home }:
let
  cfg = home.config;
in
{
  # Building the activation package does not run it or change the user's home.
  home = home.activationPackage;
  bootstrap = pkgs.runCommand "dotfiles-bootstrap-regression" {
    nativeBuildInputs = [ pkgs.bash pkgs.coreutils pkgs.just pkgs.python3 ];
  } ''
    mkdir tests nix
    cp ${../Justfile} Justfile
    cp ${../bootstrap} bootstrap
    cp ${../nix/host.sh} nix/host.sh
    cp ${../nix/install} nix/install
    cp ${../nix/brix-ssh} nix/brix-ssh
    cp ${../tests/bootstrap.py} tests/bootstrap.py
    python3 tests/bootstrap.py
    touch "$out"
  '';
  neovim = pkgs.runCommand "dotfiles-neovim-smoke" { } ''
    export HOME="$TMPDIR/home"
    export XDG_CONFIG_HOME="$HOME/.config"
    export XDG_DATA_HOME="$HOME/.local/share"
    export XDG_STATE_HOME="$HOME/.local/state"
    export XDG_CACHE_HOME="$HOME/.cache"
    export NVIM_LOG_FILE="$TMPDIR/nvim.log"
    mkdir -p "$XDG_CONFIG_HOME/nvim" "$XDG_DATA_HOME/nvim/site/pack"
    ln -s ${cfg.xdg.configFile."nvim/init.lua".source} "$XDG_CONFIG_HOME/nvim/init.lua"
    mkdir -p "$XDG_CONFIG_HOME/nvim/lua/dotfiles"
    ln -s ${cfg.xdg.configFile."nvim/lua/dotfiles/python.lua".source} "$XDG_CONFIG_HOME/nvim/lua/dotfiles/python.lua"
    ln -s ${cfg.xdg.dataFile."nvim/site/pack/hm".source} "$XDG_DATA_HOME/nvim/site/pack/hm"
    ${cfg.programs.neovim.finalPackage}/bin/nvim --headless -i NONE -c "luafile ${../tests/neovim.lua}"
    touch "$out"
  '';
  fish = pkgs.runCommand "dotfiles-fish-syntax" { } ''
    ${pkgs.fish}/bin/fish --no-execute ${cfg.xdg.configFile."fish/config.fish".source}
    touch "$out"
  '';
  tmux = pkgs.runCommand "dotfiles-tmux-pickers" {
    nativeBuildInputs = [ pkgs.bash pkgs.git pkgs.python3 pkgs.tmux ];
  } ''
    mkdir tests nix
    cp ${./tmux.py} nix/tmux.py
    cp ${../tests/tmux.py} tests/tmux.py
    python3 tests/tmux.py
    touch "$out"
  '';
}
// pkgs.lib.optionalAttrs (cfg.dotfiles.buildkite.credentialStorePath != null) {
  buildkite = pkgs.runCommand "dotfiles-buildkite-persistence" { } ''
    ${pkgs.python3}/bin/python3 ${../tests/buildkite.py} ${home.activationPackage}/home-path/bin/bk
    touch "$out"
  '';
}
