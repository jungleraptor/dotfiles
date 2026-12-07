# dotfiles

CLI tools and dotfiles managed by standalone **Home Manager** and Nix flakes
on the Apple Silicon MacBook (`macbook`, as `isaact`) and x86-64 Brix box
(`brix-root`, as `root`). Homebrew is optional.

Run `./bootstrap` for the first install and `just switch` after editing the
configuration. Use `git add` for new source files so Nix can see them. Edits
to tracked files work without staging. [INSTALL.md](INSTALL.md) covers setup,
previewing changes, and rollback. Home Manager installs the editor and tmux plugins.

Brix builds locally. Its persistent ncps cache fetches misses through a read-only
relay on the MacBook. After a pod restart, keep the Mac online and run
`brix-recover` from Fish. [Brix recovery](INSTALL.md#recovering-a-brix-pod)
requires the Mac relay even when the local cache survived.

## Configuration map

- `flake.nix` / `flake.lock`: pinned Home Manager, Nixpkgs, and editor dependencies.
- `home.nix`: shared modules and migration checks.
- `nix/profiles/`: account, packages, paths, and other settings specific to each machine.
- `nix/modules/`: Fish, Starship, direnv, fzf, Git, tmux, and Neovim configuration.
- `nvim/init.vim`: editor settings and mappings. Both `vim` and `nvim` start Neovim.
- `bootstrap` installs or reuses Nix and activates the profile. Use `nix/install` for Nix alone.
- `tests/neovim.lua` / `nix/checks.nix`: checks that run without activating a profile.

Neovim uses a separately pinned Nixpkgs 25.11 package set to retain Neovim 0.11
and the legacy Tree-sitter API. Plugins, parser sources, and native dependencies
are pinned together. Home Manager and normal packages, including ncps, follow
26.11. The [Brix signing key](INSTALL.md#brix-cache-signing-key) lives outside
the disposable cache.

Compilers, toolchains, and language servers are provided by the system or project
environment. Neovim finds servers on PATH and only autostarts those available
when it launches. Home Manager supplies the editor, plugins, and compiled syntax
parsers, without installing development toolchains.

Git credentials, CUDA, desktop applications, and login-shell selection remain
machine-owned. Runtime overrides live in `~/.local.fish`,
`~/.gitconfig.local`, and `~/.config/nvim/lsp-local.lua`.
