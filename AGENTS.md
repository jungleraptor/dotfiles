# Dotfiles

This repository manages shell tools and user configuration with standalone
Home Manager and a Nix flake. Read README.md and INSTALL.md for setup,
activation, and rollback.

## Making changes

- Prefer integrating new tools, aliases, and configuration into this
  repository through Home Manager. Keep maintained scripts in the checkout
  and declare their runtime dependencies in Nix.
- Put shared configuration in `nix/modules/` and host-specific settings in
  `nix/profiles/`. The `macbook` profile targets Apple Silicon macOS and
  `brix-root` targets x86-64 Linux.
- Edit the source and let Home Manager install it. Use manual symlinks or
  direct edits under `$HOME` only when requested or needed for a
  machine-owned setting. Keep credentials and secrets outside Git and the
  Nix store.
- This file guides work in this repository. `codex/AGENTS.md` supplies Brix's
  user-level Codex instructions.

## Checking and applying changes

- Inspect `git status` before editing and preserve existing changes.
  The Git-backed flake needs new source files in Git's index. Use
  `git add -N` when you need Nix to see a new file without staging its contents.
- Run `nix flake check . --all-systems --no-build` for evaluation changes.
  Run `nix flake check .` to build and test the current platform where applicable.
- When applying changes locally, use `just switch` from the repository root.
  See INSTALL.md for the activation preview and recovery steps.
