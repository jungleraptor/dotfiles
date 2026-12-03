# Installing and learning the Home Manager setup

`./bootstrap` runs the complete install, build, and activation flow. The manual
workflow separates these stages:

1. **Install Nix:** provides the package store and build tool.
2. **Evaluate/build:** validates configuration and creates a generation in the store.
3. **Inspect/back up:** review the generated files and prepare existing dotfiles.
4. **Switch:** links that generation into your home directory and installs its packages.

Only step 4 activates dotfiles. Building a generation does not activate it.

## 1. Install Nix

On a fresh machine, from this checkout:

```sh
./bootstrap
```

This installs Nix if needed, builds the profile, and activates Home Manager.
The defaults are `macbook` on Apple Silicon macOS, `brix-root` on x86-64 Linux,
and `linux-arm` on ARM64 Linux. For `brix-root`, start the MacBook relay first.
Use `./bootstrap --yes` to skip the installer's
confirmation or pass a profile explicitly. To install only Nix, run `./nix/install`.

### How Brix gets Nix packages

Brix builds locally and uses its writable ncps on loopback port 8501. A miss
travels over a reverse SSH forward to a read-only ncps on the MacBook. The Mac
downloads Linux substitutes from the public Nix cache over HTTPS.

```text
Brix Nix
  -> Brix ncps (127.0.0.1:8501, persistent, accepts local build uploads)
  -> Brix 127.0.0.1:8502 == SSH == Mac 127.0.0.1:8501 (read-only ncps)
  -> https://cache.nixos.org
```

The Mac preserves the original NixOS signatures. Brix verifies those signatures
before adding its own. In ncps 0.9.4, a key only applies if its name matches the
upstream URL host. The Brix service therefore uses `http://cache.nixos.org` with
`HTTP_PROXY=http://127.0.0.1:8502` scoped to that process. The HTTP request goes
through SSH. Changing the upstream URL to localhost would silently skip the
signature check. The public key is pinned in `nix/nixos-cache-public-key`.

On the Mac, activate `macbook` and make sure `brix ssh` can reach `codex-box-0`.
Home Manager installs two per-login launch agents. One serves the cache from
`~/code/.nix-cache/ncps` and runs hourly cleanup with a 10G target. The other maintains
the forward and retries after disconnects. Both listeners bind to loopback.
The Mac's own Nix settings are unchanged. Check `~/Library/Logs/ncps.log` and
`~/Library/Logs/brix-cache-relay.log` if the relay is unavailable.

On Brix, activate `brix-root`. Supervisor keeps ncps running and logs to
`~/code/.nix-cache/ncps/ncps.log`. The post-build hook uploads local outputs to this cache.
Cached packages stay usable when the laptop is asleep. New misses need the
Mac online, and source builds can still need network access. The relay only
serves Nix binary cache requests, so installer and flake source downloads still
need their usual access.

When migrating, run `just refresh` on the Mac and on Brix with this checkout.
The Mac switch retires the Applied SSH and certificate jobs. The Brix switch
removes the old managed Supervisor tunnel, freeing port 8502 if it was still
occupied. Allow the Mac a moment to reconnect. Neither switch deletes cache data.
The optional `applied` profile now uses ordinary Linux Nix settings. To retire an
existing installation there, run `just refresh applied` on that host. Remove the
old `!include /home/dev-user/.config/nix/nix.conf` line from
`/etc/nix/nix.custom.conf` if present, then run
`sudo systemctl restart nix-daemon.service` to forget the old upload hook.

Run `./tests/cache-relay` on Brix to verify an actual NixOS-signed Linux package
through both ports and check that the local cache serves the activated generation.
For a quick connectivity check, request `/nix-cache-info` on each port.

### Recovering a Brix pod

Keep the Mac awake and run `brix-recover` from Fish. The command waits for
`codex-box-0` in `fleet-research-agent-hub-0`, namespace `isaact`, then runs
`./bootstrap --yes` in the persistent `/root/code/dotfiles` checkout. You can
also run `./bootstrap` there yourself. Both require the Mac relay.

Bootstrap waits about 15 seconds for the reverse forward to reconnect.
It checks `http://127.0.0.1:8502/nix-cache-info` before installing or building
anything. If the check fails, look at the two Mac logs above and retry once
the forward is up. A working SSH shell can come up before the forward does.

During recovery, Nix fetches substitutes directly from the Mac, checks their
NixOS signatures, and builds the remaining derivations on Brix. Automatic
uploads stay disabled until Home Manager starts the local cache and uploads
the generation. Subsequent builds use port 8501 as usual.

Keep the Brix database in `~/code/.nix-cache/ncps`. It holds the local signing
key pinned in `nix/modules/nix-brix.nix`. If the database was lost, verify the
replacement key at `http://127.0.0.1:8501/pubkey`, update the pin and refresh
the profile. Recovery ignores any old `bootstrap/` subdirectory.

If a Brix checkout fails to build with an unsupported `fsmonitor--daemon.ipc`
file, Git has put a socket in the directory Nix copies for a `path:` flake.
Run `git config --local core.fsmonitor false` and `git fsmonitor--daemon stop`
in the dotfiles checkout, then retry. This setting affects only this checkout.

### Supported bootstrap targets

| Machine | Installation |
| --- | --- |
| Apple Silicon macOS | Multi-user installation with launchd; requires administrator access |
| x86-64 or ARM64 Linux with systemd | Multi-user installation; requires administrator access |
| Root Linux container without systemd | Root-only installation with `--init none` |

For non-root Linux without systemd, first arrange an existing Nix installation or
a writable `/nix` and follow the official [single-user installation instructions](https://nix.dev/manual/nix/stable/installation/installing-binary.html#single-user-installation).
The bootstrap does not silently select a root-only installation for a non-root account.

In Bash or Zsh, load the NixOS installer environment into your current shell:

```sh
. /nix/var/nix/profiles/default/etc/profile.d/nix-daemon.sh
nix --version
```

In Fish, source the adjacent `nix-daemon.fish` file instead. For an upstream
single-user install, use `~/.nix-profile/etc/profile.d/nix.sh` (or `nix.fish`).
Because shell profiles are untouched, repeat this in a fresh shell until you
choose to add the source line yourself. Home Manager's Fish config loads Nix.

The installer may report shell self-test warnings with `--no-modify-profile`:
those shells have not sourced Nix yet. Verify `nix --version` after sourcing it.

## 2. Select and inspect a profile

| Flake profile | System | Default account/home |
| --- | --- | --- |
| `brix-root` | x86_64-linux | root, `/root` |
| `applied` | x86_64-linux | isaact, `/home/dev-user` |
| `linux-user` | x86_64-linux | isaac, `/home/isaac` |
| `linux-arm` | aarch64-linux | isaac, `/home/isaac` |
| `macbook` | aarch64-darwin | isaact, `/Users/isaact` |

The Mac profile is configured for `isaact`. If a Linux devbox uses another login,
edit both account fields in `nix/profiles/linux-user.nix` to match it. These values
are explicit configuration, not inferred from the shell running Nix.

On Linux, Fish prefers the OpenAI Git/GitHub wrappers in `/opt/openai/og/bin`,
then `/opt/openai/native/bin`, ahead of Nix when those directories exist. Other
Home Manager tools remain available from the Nix profile.

On this Mac, use `dotfiles_profile=macbook` in the commands below. Its Fish
configuration includes the OpenAI helper and Homebrew paths, with Cargo appended.
Fish loads `~/.openai/shprofile/openai_env_vars` at runtime when readable and sets
`PYTHONSAFEPATH=1`. This machine-owned file stays outside the Nix store.
Buildkite credentials come from the CLI's OAuth store as described below.
The OpenAI Python venv is left to each checkout's direnv configuration.

The Mac profile installs Alacritty and manages its TOML configuration. Home
Manager copies macOS app bundles into `/Applications/Home Manager Apps` so they
appear in Applications and can be indexed by Spotlight. Keep that directory
exclusive to Home Manager: activation synchronizes and removes unmanaged files
inside it. Any existing `/Applications/Alacritty.app` remains a separate install;
remove that old copy after verifying the managed app. The profile also installs
`nerd-fonts.hack`, including Hack Nerd Font Mono, into `~/Library/Fonts/HomeManager`
for macOS applications. Alacritty starts the Home Manager Fish login shell and does not import
the old external Doom One theme.

The examples below use Bash/Zsh and the Brix profile:

```sh
dotfiles_profile=brix-root
nix flake show "path:$PWD"
nix flake check "path:$PWD" --all-systems --no-build
```

`--no-build` evaluates the checks for all supported systems. It does not prove
that the packages build or that runtime tests pass. Actual macOS builds require
a Mac or a configured macOS builder.

`path:$PWD` includes the new files while they are still untracked. Once the new
files are added to Git, `.` can be used instead. Keep secrets outside this
checkout: Nix copies configuration sources into its store.

The lockfile fixes exact versions. None of the build/switch commands below
update it. `home.stateVersion = "22.05"` preserves compatibility defaults from
the original configuration; it is not a package version and should not be bumped
as part of routine upgrades.

## 3. Build without activating

Run the Home Manager CLI from this flake's pinned input:

```sh
nix run "path:$PWD#home-manager" -- build --flake "path:$PWD#$dotfiles_profile"
ls -la result/home-files
less result/home-files/.gitconfig
less result/home-files/.tmux.conf
```

`result` points to the generated environment in `/nix/store`. Your live dotfiles
are unchanged. The full checks also build the profile and run Neovim and Fish
checks in temporary homes:

```sh
nix flake check "path:$PWD"
```

The editor check loads the configured plugins, parsers, queries, mappings, and
optional language-server settings. It does not require installed language servers.
Test language-server behavior with your projects' toolchains after activation.

## 4. Migrating existing dotfiles

Before the first switch, review your existing Git config. Preserve machine/work
identity, credential helpers, and includes in `~/.gitconfig.local`. Do not overwrite
existing local override files. Home Manager does not manage `~/.config/gh` or SSH
keys, and does not run any authentication setup.

The old Dotbot configuration symlinks the **whole Neovim directory** to this
checkout. Move that symlink aside before switching; do not copy the new init.lua
through it. The activation guard also rejects an old init.vim alongside the new
init.lua. This prevents modifying the checkout or leaving conflicting init files.

After inspecting the build, this optional first-migration snippet backs up the
destinations the new configuration will manage. `mv` moves symlinks themselves,
preserving the checkout they pointed to. Run this only when you are ready to
replace those files:

```sh
dotfiles_backup="$HOME/.local/state/dotfiles-backups/$(date -u +%Y%m%dT%H%M%SZ)-$$"
mkdir -p "$dotfiles_backup"
for dotfiles_relative in \
  .config/nvim .config/fish/config.fish \
  .config/alacritty/alacritty.toml \
  .config/starship.toml .gitconfig .config/git/config .tmux.conf \
  .config/tmux/tmux.conf .vim .vimrc \
  .config/clangd/config.yaml Library/Preferences/clangd/config.yaml
do
  if [ -e "$HOME/$dotfiles_relative" ] || [ -L "$HOME/$dotfiles_relative" ]; then
    mkdir -p "$(dirname "$dotfiles_backup/$dotfiles_relative")"
    mv "$HOME/$dotfiles_relative" "$dotfiles_backup/$dotfiles_relative"
  fi
done
printf 'Backup: %s\n' "$dotfiles_backup"
```

If a destination is managed by the devbox image and cannot be moved, stop and
adapt that profile's file ownership first. Do not force-overwrite injected config.
Home Manager refuses unexpected file collisions rather than deleting them.

## 5. Preview, then switch when ready

```sh
nix run "path:$PWD#home-manager" -- -n switch --flake "path:$PWD#$dotfiles_profile"
# The following command activates the new dotfiles:
nix run "path:$PWD#home-manager" -- switch --flake "path:$PWD#$dotfiles_profile"
```

Run activation as the account named by the profile. Use root only for `brix-root`;
do not use `sudo home-manager switch` for your normal Mac/Linux account.

After switching, open Fish explicitly:

```sh
"$HOME/.nix-profile/bin/fish"
```

Login-shell changes are deliberately separate. You can configure your terminal
to start the profile's Fish binary without changing `/etc/shells` or `chsh`.

Check `type -a nvim fish git`, start tmux, and open representative Python, Rust,
C++, and Lua projects. Home Manager does not install LLVM/Clang, compilers,
language servers, or standalone Python/Node/Rust toolchains. Neovim uses
`clangd`, `pyright-langserver`, `rust-analyzer`, and `lua-language-server` from
PATH, or the executable paths in `lsp-local.lua`. Missing servers do not autostart;
syntax highlighting and non-LSP completion remain available. Launch Neovim from
the project's environment, and restart it after installing a server or changing
PATH. Plugins and precompiled Tree-sitter parsers remain Nix-managed; their build
dependencies are separate from the tools installed into your home environment.

C++ still needs a suitable `compile_commands.json`. Rust
uses `rust-project.json` when present at the project root, otherwise normal
Cargo discovery. Python uses your project's Python environment. The tools do
not replace project build systems or install CUDA.

## Local overrides

### Fish history on Brix

The `brix-root` profile sets `XDG_DATA_HOME=/root/code/.local/share`, keeping
Fish history at `/root/code/.local/share/fish/fish_history` on the persistent
volume. Other apps using XDG data directories also store their data there.
The Fish launcher sets the variable before Fish starts, because setting it in
`config.fish` is too late for Fish's own data directory. Other profiles keep
their default data location. After pod recreation, rerun `./bootstrap` to restore
the packages and configuration; existing data stays on the volume.

### Buildkite OAuth

Home Manager installs the pinned `bk` CLI, including during bootstrap recovery.
Authenticate separately on each machine:

```sh
bk auth login --org openai-mono --scopes "read_only write_builds"
```

On Brix, use the device flow:

```sh
bk auth login --org openai-mono --scopes "read_only write_builds" --device
```

The Brix profile configures `bk` to keep its OAuth access and refresh tokens in
`/root/code/.buildkite/credentials.json`, on the persistent volume. The directory
is private (`0700`) and the file is owner-readable/writable only (`0600`). This
file contains unencrypted credentials: keep it out of source control and shared
backups. The CLI writes refreshed tokens directly to this file, so pod recreation
does not reset the login. Rerun bootstrap to restore the CLI and shell hooks; no
login is needed unless the credentials have expired or been revoked. The wrapper
also supplies the default organization if the pod's `bk.yaml` has been lost.
`bk auth logout` removes the persisted login.

Other profiles keep the native credential store (including the macOS keychain).
On another headless Linux host without a keyring, the temporary alternative is:

```sh
bk auth login --org openai-mono --scopes "read_only write_builds" --device --credential-store shm
```

Approve the device code in your browser. Without the Brix path override, the
in-memory store requires login again after a restart. The Brix wrapper uses the
CLI's `BUILDKITE_CREDENTIAL_STORE=shm` backend with
`BUILDKITE_CREDENTIAL_STORE_PATH` pointing at the persistent file; these defaults
can be explicitly overridden in the environment. The token helper uses the same
managed CLI, so it reads and refreshes the same store as interactive `bk` commands.

After activating this configuration, Fish and Bash login shells export
`BUILDKITE_API_KEY` and `BUILDKITE_TOKEN` from the OAuth store. Fish checks token
expiry before commands; Bash checks at login-shell startup. Run
`buildkite_refresh --force` to refresh an existing shell manually.
An inherited `BUILDKITE_API_TOKEN` is cleared after a successful refresh so it
cannot disable the CLI's own OAuth refresh. Failed refreshes clear stale exports.

The Bash hook is appended after existing `.bash_profile` contents, with a one-time
backup at `.bash_profile.before-buildkite-oauth`. It preserves OpenAI's startup
loader. Tokens are never evaluated by Nix or saved into this repository; the old
`~/.config/buildkite/api-token` file is no longer read. Programs already running
retain their original environment and must obtain fresh credentials themselves.

Activation also sets `features.shell_snapshot = false` in an existing Codex
configuration (backing it up once to `config.toml.before-buildkite-oauth`). New
Codex sessions then run normal shell startup for each command instead of reusing
expiring credentials from a snapshot. Existing Codex sessions can source
`~/.config/buildkite/oauth-env.sh` before Buildkite commands until restarted.
Sandboxed commands still need permission to access the CLI's credential store and
to write refreshed credentials; this setup does not change sandbox permissions.

- `~/.local.fish`: sourced after the shared Fish configuration.
- `~/.gitconfig.local`: included after the shared Git settings and Perforce include.
- `~/.config/nvim/lsp-local.lua`: return a table of per-server overrides, for example:

```lua
return {
  clangd = {
    cmd = { '/path/to/project/clangd', '--header-insertion=never' },
  },
}
```

Home Manager automatically installs the Python worktree helper from
`nvim/lsp-monorepo.lua` as `~/.config/nvim/lua/dotfiles/python.lua`. Neovim loads
it before `lsp-local.lua`, so local overrides still take precedence. Run
`just refresh` and restart Neovim after changing the helper. The normal bootstrap
and refresh workflows restore it after pod recreation; no manual symlink is needed.
The helper selects the nearest ancestor `.venv/bin/python`, stopping at the
checkout's `.git` file or directory. In oaipkg checkouts it also discovers source
roots from the available `lib`, `project`, `model-runner`, `api`, and `oaipackaging` manifests,
including `src` layouts. All paths come from the file's own checkout, so sibling
worktrees remain independent even when you open them from an unrelated directory.
Project Pyright settings and open-file diagnostics still apply.

Source paths let Pyright navigate first-party code without installing or building
it; they do not provide third-party dependencies or native extensions. Install
those through the project's documented `oaipkg installoai PROJECT` or
`applied pkg install PROJECT` workflow in its environment when needed. Opening
Neovim does not trigger oaipkg bootstrap or missing-package repair.
Use `:LspInfo` to inspect the attached server and project root, and
`:lua print(vim.inspect(vim.lsp.get_clients({bufnr=0})[1].config.settings.python))`
to inspect the interpreter and source paths.

Neovim settings stay in `nvim/init.vim` and `vimrc`; plugin and parser lists live
in `nix/modules/neovim.nix`. Rebuild/switch after editing managed files. Parser
installation is disabled at runtime because Nix supplies the compiled parsers.
The pinned LSP plugin still supports the existing setup API and emits its upstream
deprecation notice. Migrating that API and the rewritten Tree-sitter API can be
done separately from this portability change.

Clipboard forwarding on headless boxes depends on your terminal's OSC 52 support;
test it over your usual SSH connection. macOS uses its native clipboard support.

## Updates and rollback

Home Manager records the activated flake profile in
`~/.config/just/config.just`. From this checkout, `just refresh` reuses that
profile automatically and activates it. Brix builds locally.

Use these recipes after the initial Home Manager installation described above.
That activation writes the selected profile into the required config file, so
`just refresh` needs no profile argument. If Home Manager was installed before
this feature, run the switch command in section 5 once to generate the file.
Explicit overrides such as `just refresh macbook` remain available; a successful
activation updates the saved default.

Update the main tools independently from the compatibility-pinned editor:

```sh
nix flake update nixpkgs home-manager --flake "path:$PWD"
nix flake check "path:$PWD"
home-manager build --flake "path:$PWD#$dotfiles_profile"
home-manager switch --flake "path:$PWD#$dotfiles_profile"
```

Update `nixpkgs-editor` separately when deliberately upgrading the editor stack.
Keep previous generations until the new one has been tested:

```sh
home-manager generations
```

To restore one, run the `activate` script inside its listed store directory:
`/nix/store/<previous-home-manager-generation>/activate`. This restores managed
configuration and packages, not application state. For the initial migration
there is no previous Home Manager generation: keep the backup above so you can
restore those original files. Avoid deleting old generations or garbage-collecting
the store until you are happy with the migration.
