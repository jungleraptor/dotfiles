# dotfiles

Portable CLI tools and dotfiles managed by standalone **Home Manager** and Nix
flakes. macOS uses a normal user account; Linux supports both normal users and
root-run devboxes without systemd. Homebrew is not required.

Start with [INSTALL.md](INSTALL.md). Installation, building, and activation are
available separately so you can inspect the result before changing your home directory.

Brix builds locally. Its persistent ncps cache fetches misses through a read-only
relay on the MacBook. After a pod restart, keep the Mac online and run
`brix-recover` from Fish. [Brix recovery](INSTALL.md#recovering-a-brix-pod)
requires the Mac relay even when the local cache survived.

## Configuration map

- `flake.nix` / `flake.lock`: pinned Home Manager, Nixpkgs, and editor dependencies.
- `home.nix`: shared modules and migration checks.
- `nix/profiles/`: username, home directory, and platform selection.
- `nix/modules/`: Fish, Starship, direnv, fzf, Git, tmux, Neovim, and Vim configuration.
- `nix/platforms/`: Linux CUDA PATH, macOS OpenAI/Homebrew PATH and Alacritty config,
  and platform-specific clangd locations.
- `nvim/init.vim` / `vimrc`: editor behavior, kept in Vimscript and Lua.
- `bootstrap` installs or reuses Nix and activates the profile. Use `nix/install` for Nix alone.
- `tests/neovim.lua` / `nix/checks.nix`: checks that run without activating a profile.

Neovim uses a separately pinned Nixpkgs 25.11 package set to retain Neovim 0.11
and the legacy Tree-sitter API. Plugins, parser sources, and native dependencies
are pinned together. Normal packages and Home Manager follow 26.05.

Compilers, toolchains, and language servers are provided by the system or project
environment. Neovim finds servers on PATH and only autostarts those available
when it launches. Home Manager supplies the editor, plugins, and compiled syntax
parsers, without installing development toolchains.

Git credentials, CUDA, desktop applications, and login-shell selection remain
machine-owned. Runtime overrides live in `~/.local.fish`,
`~/.gitconfig.local`, and `~/.config/nvim/lsp-local.lua`.

The old Makefile, Brewfile, and Dotbot installer remain as migration references.
They are superseded by this workflow; do not run `make` or `./install` to apply
these Home Manager configs. There is no `PlugInstall`, `TSUpdate`, or TPM step.
