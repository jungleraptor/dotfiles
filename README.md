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

## tmux projects and worktrees

Press `Ctrl-a`, then one of these keys. Both pickers also run directly from a
shell. Press `Esc` to cancel.

| Key | Command | Action |
| --- | --- | --- |
| `s` | Built into tmux | Switch among running sessions. |
| `f` | `tmux-sessionizer` | Search running sessions, top-level directories in `~/code`, and their Git worktrees. |
| `w` | `tmux-worktrees` | Pick a repository and a local branch, or create a branch from that repository's current HEAD. |
| `F` | `tmux-sessionizer ~/code/dotfiles` | Open or switch to the dotfiles session. |
| `T` | `tmux-sessionizer ~/code/tigris` | Open or switch to the Tigris session. |
| `C` | `switch-client -t '=codex:'` | Switch to the running `codex` session. |

Use `w` to start work on a branch, then `f` to jump back to it. Both commands
reuse a session by its starting directory. If you close the session, the checkout
stays on disk and either command can open a fresh session there.

For example, creating `feature/theme` in `dotfiles` opens the session
`dotfiles(feature/theme)` in `~/code/dotfiles/.worktrees/feature/theme`.
Home Manager ignores `/.worktrees/` in your personal Git ignore file. Both
pickers use `git worktree list` to find existing checkouts wherever they live.

After `just switch`, press `Ctrl-a r` in an existing tmux server to reload the bindings.

### Project-specific worktree setup

When `Ctrl-a w` creates a Tigris worktree, setup runs in the new session's
first pane. You can switch away while it runs. For branch `feature/foo`,
the session starts in `~/code/tigris/.worktrees/feature/foo/tigris`. Tigris
creates a pinned `openai` checkout beside it with a virtualenv for the pair.
Fish starts after setup and direnv activates the environment.

Opening an existing checkout skips setup, even if its session was closed.
If setup fails, the pane keeps the error output and opens a shell. Run
`tmux-worktrees setup` anywhere inside the linked Tigris checkout to retry.
The OpenAI sibling is a separate Git worktree. Check both for changes before
removing either one.

To opt in another trusted project, add an entry to `worktreeProjects` in
[`nix/modules/tmux.nix`](nix/modules/tmux.nix) and run `just switch`.
The key is the directory name under `~/code`. Both settings are optional.

- `environment` points to a TOML file relative to the source checkout.
  The picker runs its `[setup].script` in Bash from the new checkout with
  `CODEX_SOURCE_TREE_PATH` set to the source directory. Scripts can run
  code from the selected branch. Use `.envrc` for activation in Fish since
  exports in the setup process are temporary.
- `nested = true` puts the checkout in `.worktrees/<branch>/<project>`,
  leaving room for sibling repositories. The default is `.worktrees/<branch>`.

## Local and remote tmux sessions

Run `th` in Fish on the MacBook or Brix to pick a running local session,
`th list` to print the names, or `th 'session name'` to open a session by name.
The alias runs `tw-ssh --local`. It attaches from a plain shell and switches
sessions from inside tmux.

Run `ts` in Fish to pick a running session on `codex-dev`. Run `ts list`
to print the names, or `ts 'session name'` to attach directly. Pass
`--host user@server` to use another host. On `codex-dev`, detach with
`Ctrl-a d`.

On the Mac, source the Home Manager snippet from your existing `~/.zshrc`
to use both aliases in Zsh.

```zsh
tw_ssh_config="${XDG_CONFIG_HOME:-$HOME/.config}/zsh/tw-ssh.zsh"
[[ ! -r "$tw_ssh_config" ]] || source "$tw_ssh_config"
unset tw_ssh_config
```

## Configuration map

- `flake.nix` / `flake.lock`: pinned Home Manager, Nixpkgs, and editor dependencies.
- `home.nix`: shared modules and migration checks.
- `nix/profiles/`: account, packages, paths, and other settings specific to each machine.
- `nix/modules/`: Fish, Starship, direnv, fzf, Git, tmux, and Neovim configuration.
- [`codex/AGENTS.md`](codex/AGENTS.md) supplies [personal Codex instructions on Brix](INSTALL.md#codex-instructions-on-brix).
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
