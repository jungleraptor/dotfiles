# Installing the dotfiles

Run commands from this Git checkout. Set up the MacBook first so Brix can
reach its Nix cache. Both `./bootstrap` and `just switch` select the profile
automatically. An optional profile argument must match the machine and account.

| Profile | Run as | Nix installation |
| --- | --- | --- |
| `macbook` | `isaact` on Apple Silicon macOS | Multi-user with launchd, requires administrator access |
| `brix-root` | `root` on x86-64 Brix | Container install with `--init none` |

## First install

Review [existing dotfiles](#migrating-existing-dotfiles) before activating.
To preview changes first, see [manual setup](#manual-install-and-preview).

For Brix, provision the [cache signing key](#brix-cache-signing-key), keep the
Mac awake, and check that `brix ssh` on the Mac can reach `codex-box-0`.
After a pod restart, use [Brix recovery](#recovering-a-brix-pod).

```sh
./bootstrap
"$HOME/.nix-profile/bin/fish"
```

Bootstrap installs or reuses Nix, builds the profile, and **activates it**.
Use `./bootstrap --yes` to skip the Nix installer's confirmation. Opening
Fish loads Nix without changing your login shell. Check `type -a nvim fish git`,
try tmux, and run `just switch` after subsequent edits.

## Migrating existing dotfiles

- Save your existing files and machine-specific settings. Bootstrap requests
  timestamped backups for conflicting files. A manual switch expects you to
  resolve conflicts yourself.
- Merge local Git identity, credential helpers, and includes into
  `~/.gitconfig.local`. Home Manager reads it after the shared settings and
  Perforce include. SSH keys and `~/.config/gh` stay under your control.
- If `~/.config/nvim` is a symlink, move the **link itself** to a backup.
  Also move aside any existing `~/.config/nvim/init.vim`. Activation stops
  on either condition to protect the link target and avoid competing init files.
- Reserve `/Applications/Home Manager Apps` for managed apps on the Mac.
  Activation synchronizes this directory and removes unmanaged files inside it.
- Activation also updates Bash startup and existing Codex settings for
  [Buildkite OAuth](#buildkite-oauth).

## Manual install and preview

Use this workflow on the Mac or an already configured Brix box. For initial
Brix setup and recovery, use `./bootstrap` so Nix can reach the Mac relay
before the local cache is running.

### Install Nix alone

Run in Bash or Zsh. The installer leaves shell profiles alone. Source the
environment in each fresh shell and check the version, especially if the
install checks warned about PATH. In Fish, source the adjacent
`nix-daemon.fish` until the managed Fish configuration does this for you.

```sh
./nix/install
. /nix/var/nix/profiles/default/etc/profile.d/nix-daemon.sh
nix --version
```

### Build and inspect

Nix copies tracked working files into its store, including unstaged edits.
Use `git add` for new files and keep secrets out of Git.

```sh
source ./nix/host.sh
profile=$(host_profile)
nix flake check . --all-systems --no-build
nix run .#home-manager -- build --flake ".#$profile"
ls -la result/home-files
less result/home-files/.gitconfig
less result/home-files/.tmux.conf
nix flake check .
nix run .#home-manager -- -n switch --flake ".#$profile"
```

The first check evaluates both systems. The full check builds the local
profile and tests bootstrap, Fish syntax, the tmux pickers, and Neovim, plus
Buildkite persistence on Brix. Run it on each machine to exercise both platforms.
The last command previews activation. Review conflicts against `result/home-files`.

### Activate

When ready, run this in the same shell.

```sh
nix run .#home-manager -- switch --flake ".#$profile"
"$HOME/.nix-profile/bin/fish"
```

## Recovering a Brix pod

Run `brix-recover` from Fish **on the Mac** and keep the laptop awake. It waits
for `codex-box-0` in `fleet-research-agent-hub-0`, namespace `isaact`, then
runs `./bootstrap --yes` in the persistent `/root/code/dotfiles` checkout.
You can also run `./bootstrap` there yourself.

Every Brix bootstrap needs the Mac relay. Before installing or building,
bootstrap waits about 15 seconds for `http://127.0.0.1:8502/nix-cache-info`
on Brix. SSH can come up before the reverse forward. If the check fails,
inspect `~/Library/Logs/ncps.log` and `~/Library/Logs/brix-cache-relay.log`
on the Mac and retry once the forward is up.

During recovery, Nix pulls substitutes directly from the Mac, checks NixOS
signatures, and builds the rest on Brix. Automatic uploads stay disabled until
Home Manager starts the local cache and uploads the generation.

### Brix cache signing key

Keep `~/code/.nix-cache/signing-key` on the persistent Brix volume and back it
up securely. On a new box, restore this root-owned file with mode `0600` before
bootstrap. A pod restart normally preserves it. Home Manager checks that it
matches `nix/brix-cache-public-key` before changing the cache service.

ncps reads this file at startup and also stores a copy in its database. Treat
both as secrets. Only the public key belongs in Git. If rebuilding the cache,
keep the signing key and replace only the stopped service's `ncps-v2` directory.

### How Brix gets Nix packages

```text
Brix Nix
  -> Brix ncps (127.0.0.1:8501, persistent, accepts local build uploads)
  -> Brix 127.0.0.1:8502 == SSH == Mac 127.0.0.1:8501 (read-only ncps)
  -> https://cache.nixos.org
```

- On the Mac, two per-login launch agents serve `~/code/.nix-cache/ncps-v2`
  and maintain the SSH forward. The cache runs hourly cleanup with a 10G
  target. Both listeners bind to loopback. The Mac keeps its own Nix settings.
- On Brix, Supervisor runs ncps and logs to `~/code/.nix-cache/ncps-v2/ncps.log`.
  `/root/.config/nix/nix.conf` selects port 8501 and a post-build hook uploads
  local outputs. Cached packages remain available while the Mac sleeps.
  Misses need the relay. Installer, flake, and source downloads still need
  their usual network access.

The Mac preserves NixOS signatures. Brix verifies them against
`nix/nixos-cache-public-key` before adding its own signature. ncps
matches keys by upstream hostname. Keep `http://cache.nixos.org` as the Brix
upstream and `HTTP_PROXY=http://127.0.0.1:8502` scoped to that process. This
routes HTTP through SSH. A localhost upstream would skip signature checks.

On Brix, request `/nix-cache-info` on each port to check connectivity.
Run `./tests/cache-relay` to verify a signed Linux package through both ports
and the active generation in the local cache.

## Shell and terminal

- Put local Fish settings in `~/.local.fish`. Fish reads
  `~/.openai/shprofile/openai_env_vars` at runtime if available, sets
  `PYTHONSAFEPATH=1`, and leaves Python environments to each checkout's direnv.
- On Brix, Fish prefers Git/GitHub wrappers in `/opt/openai/og/bin` and
  `/opt/openai/native/bin` when present. The launcher sets `XDG_DATA_HOME`
  to `/root/code/.local/share` before Fish starts. This keeps `fish/fish_history`
  and other XDG data on the persistent volume. Neovim defaults to the same
  location so it can find plugins in bare SSH sessions.
- On the Mac, Fish includes OpenAI, Homebrew, and Cargo paths. Each new
  Alacritty window runs `ssh codex-dev` once in the managed Fish login shell.
  The SSH alias creates or attaches to the remote `codex` tmux session.
  Press `Ctrl-a`, then `d` to detach and return to local Fish. If SSH fails,
  you also get a local prompt. Run `ssh codex-dev` there to reconnect.
  To start locally, run `alacritty -e ~/.nix-profile/bin/fish --login`.
  For other terminals, select `~/.nix-profile/bin/fish` or change your login
  shell separately.

Alacritty uses all four styles of Hack Nerd Font Mono from
`~/Library/Fonts/HomeManager`. If it falls back to Menlo, inspect
`$TMPDIR/Alacritty-<pid>.log` while the process is running. Once macOS sees
the family, test a fresh managed instance with
`open -n "/Applications/Home Manager Apps/Alacritty.app"`.

## Codex instructions on Brix

Edit [codex/AGENTS.md](codex/AGENTS.md) and run `just switch` on Brix.
Home Manager links `~/.codex/AGENTS.md` to the version in its current generation.
If an existing regular file is there, move it aside before running `just switch`
to replace it with the link. Brix manages `AGENTS.override.md` separately.
The MacBook profile leaves personal instructions alone.

## Buildkite OAuth

Authenticate on each machine with the managed `bk` CLI.

```sh
# Mac
bk auth login --org openai-mono --scopes "read_only write_builds"

# Brix
bk auth login --org openai-mono --scopes "read_only write_builds" --device
```

The Mac uses Keychain. On Brix the wrapper defaults to `openai-mono` and
sets `BUILDKITE_CREDENTIAL_STORE=shm` with `BUILDKITE_CREDENTIAL_STORE_PATH`
pointing to `/root/code/.buildkite/credentials.json`. Environment overrides
take precedence. The CLI and token helper share this persistent login across
pod restarts. Log in again if credentials expire or get revoked. Use
`bk auth logout` to remove them.

**Brix stores access and refresh tokens unencrypted.** Keep the directory
private (`0700`), the file owner-only (`0600`), and both out of Git and
shared backups. Sandboxed commands need access to read and refresh the store.

Fish checks expiry before commands. Bash checks at login. Both export
`BUILDKITE_API_KEY` and `BUILDKITE_TOKEN`, clear stale exports on failure,
and clear inherited `BUILDKITE_API_TOKEN` on success so OAuth can refresh.
Run `buildkite_refresh --force` to refresh an existing shell. Already running
programs retain their own environment.

Activation appends the Bash hook to `~/.bash_profile` and sets
`features.shell_snapshot = false` in an existing `~/.codex/config.toml` so
new Codex sessions load fresh tokens. Activation backs up each existing file
once with a `.before-buildkite-oauth` suffix when changing it. The token helper
disables Buildkite CLI telemetry for its own auth lookups so a blocked telemetry
request cannot interrupt login shell startup. In an older session, source
`~/.config/buildkite/oauth-env.sh` before Buildkite commands or restart.

## Neovim

Both `vim` and `nvim` launch Neovim. Edit settings in `nvim/init.vim` and
manage plugins and compiled Tree-sitter parsers in `nix/modules/neovim.nix`.
Run `just switch` and restart Neovim after changes. Test clipboard forwarding
over SSH with a terminal that supports OSC 52. macOS uses its native clipboard.

Launch Neovim in the project environment. Supply compilers, toolchains, and
language servers there. Only available servers autostart. Highlighting and
non-LSP completion work independently. Restart after PATH changes.

- `clangd` needs a suitable `compile_commands.json`.
- `rust-analyzer` uses `rust-project.json` at the project root when present,
  otherwise Cargo discovery.
- `lua-language-server` and `pyright-langserver` also come from PATH.

Override server settings locally in `~/.config/nvim/lsp-local.lua`.

```lua
return {
  clangd = {
    cmd = { '/path/to/project/clangd', '--header-insertion=never' },
  },
}
```

Home Manager installs `nvim/lsp-monorepo.lua` as
`~/.config/nvim/lua/dotfiles/python.lua`. It loads before local overrides and
selects the nearest `.venv/bin/python` within the file's Git checkout.
In oaipkg worktrees it discovers source roots from `lib`, `project`,
`model-runner`, `api`, and `oaipackaging` manifests, including `src` layouts.
Project Pyright settings and open-file diagnostics still apply. The helper
skips automatic oaipkg setup and repair. Install third-party dependencies
and native extensions through your project workflow.

Use `:LspInfo` to check the attached server and root. Inspect Pyright's
interpreter and search paths in a Python buffer with
`:lua print(vim.inspect(vim.lsp.get_clients({bufnr=0})[1].config.settings.python))`.

## Updates and rollback

For the 26.11 upgrade, run `just switch` on the Mac first. Keep it online for
the cache relay, then run `just switch` on Brix. Both machines start fresh in
`~/code/.nix-cache/ncps-v2` to avoid an [ncps migration bug](https://github.com/kalbasit/ncps/issues/1562).
Brix keeps its signing identity and uploads the new generation. Other packages
return to the caches as needed. Run `./tests/cache-relay` on Brix after switching.

The old `~/code/.nix-cache/ncps` directories remain available for rollback.
Keep them until you have verified the new caches and recovered any older local
builds you still need. The old Brix database also contains the private key.

For ordinary changes, run `just switch` from the checkout. To update the
locked tools, test the new versions before activating.

```sh
nix flake update nixpkgs home-manager
nix flake check .
just switch
```

Update `nixpkgs-editor` separately when upgrading the editor stack. Keep
`home.stateVersion = "22.05"` for compatibility with existing settings.

To roll back, run `home-manager generations` and execute `activate` in the
previous generation's listed store directory, e.g.
`/nix/store/<previous-home-manager-generation>/activate`. Wait to garbage-collect
until you've tested the replacement. Rollback restores managed configuration
and packages. Keep separate backups of application state and original dotfiles.
