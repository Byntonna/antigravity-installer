# Google Antigravity 2.x Linux Installer

A standalone, user-space Bash installer, updater, and uninstaller for **Google Antigravity 2.x** on Linux (`x86_64` and `ARM64`).

It installs Antigravity strictly inside your home directory without requiring `sudo`, sets up CLI commands and a desktop entry, and provides atomic updates with rollback-safe release directories.

> [!NOTE]
> This is an unofficial community installation script. All application releases are fetched directly over HTTPS from Google's official release endpoints and Google Cloud Storage.

## Requirements

- **OS:** Linux (`x86_64` / `amd64` or `aarch64` / `arm64`)
- **Privileges:** Regular user account (running as `root` / `sudo` is blocked by design)
- **Tools:** `bash`, `curl`, `python3`, `tar`, `gzip`, `flock`, `readlink`, `mktemp`, `install`

## Quick Start

Download the script and run it:

```bash
curl -fsSLO https://raw.githubusercontent.com/Byntonna/antigravity-installer/main/install-antigravity.sh
bash install-antigravity.sh
```

Or clone the repository:

```bash
git clone https://github.com/Byntonna/antigravity-installer.git
cd antigravity-installer
bash install-antigravity.sh
```

> Do not pipe the script directly into `bash` (`curl ... | bash`) — the installer copies itself into `~/.local/bin/antigravity-update` and must be run as a local file.

Once finished, launch Antigravity from your terminal or desktop application menu:

```bash
antigravity
```

> If `~/.local/bin` was not already in your `PATH`, the installer adds it to your shell configuration automatically. Restart your terminal to apply the change.

## Usage

After the initial installation, the script installs itself as `antigravity-update` in `~/.local/bin`, so you can manage Antigravity from anywhere:

| Command | Description |
| :--- | :--- |
| `antigravity` | Launch Google Antigravity |
| `antigravity-update` | Update to the latest 2.x release (if a newer build is available) |
| `antigravity-update --check` | Check the installed and latest available versions without modifying files |
| `antigravity-update --force` | Force re-download and reinstall the latest release |
| `antigravity-update --uninstall` | Remove Antigravity (prompts `[y/N]` before deleting configuration and user data) |
| `antigravity-update --help` | Show CLI usage and options |

You can also pass `--check`, `--force`, `--uninstall`, or `--help` directly to `bash install-antigravity.sh`.

## How It Works & Safety

- **HTTPS-only official downloads:** Queries Google's release API (`antigravity-hub-auto-updater-*.run.app/releases`), falls back to `https://antigravity.google/releases/`, and downloads release tarballs over HTTPS from `storage.googleapis.com/antigravity-public/antigravity-hub`.
- **No `sudo` required:** Installs exclusively under `$HOME` and refuses to run as `root`.
- **Atomic updates:** Extracts each build into a versioned staging directory, verifies the `antigravity-app` (or legacy `antigravity`) executable, and atomically swaps the `current` symlink. The previous release is retained alongside the current one while older builds are pruned.
- **Collision protection:** Managed files (`antigravity`, `antigravity-update`, `antigravity-app.desktop`) carry an installer marker (`antigravity-hub-user-installer-v1`). The installer refuses to overwrite or delete files that it does not manage; a legacy managed `antigravity.desktop` is migrated and cleaned up automatically.
- **Downgrade & concurrency protection:** Prevents accidental downgrades unless `--force` is specified, and uses `flock` to prevent concurrent installs, updates, or uninstalls.
- **Adaptive terminal UI:** Displays an interactive progress UI in TTY terminals when `python3` is available, automatically falling back to plain logs in non-interactive shells or when `TERM=dumb`. Honors `NO_COLOR`.

## Files Created

| Path | Purpose |
| :--- | :--- |
| `~/.local/opt/antigravity-hub/` | Installed release directories, `current` symlink, lock file, and `antigravity.png` icon |
| `~/.local/bin/antigravity` | Shell launcher pointing to `current/antigravity-app` (with fallback to `current/antigravity`) |
| `~/.local/bin/antigravity-update` | Installed copy of the updater/uninstaller script |
| `${XDG_DATA_HOME:-~/.local/share}/applications/antigravity-app.desktop` | Desktop menu shortcut with `StartupWMClass=antigravity-app` (or `antigravity.desktop` for legacy releases) |
| `~/.bashrc`, `${ZDOTDIR:-~}/.zshrc`, `~/.config/fish/conf.d/antigravity.fish`, or `~/.profile` | `PATH` entry for `~/.local/bin` (added only if not already in `PATH`) |

## Uninstalling

```bash
antigravity-update --uninstall
```

This always removes the installed application binaries (`~/.local/opt/antigravity-hub`), launcher (`~/.local/bin/antigravity`), updater (`~/.local/bin/antigravity-update`), desktop shortcut, and the installer's `PATH` block from your shell configuration.

If configuration, cache, state, or user data directories are found, the uninstaller lists them and prompts for confirmation (`[y/N]`, defaulting to **No**, and automatically keeping them in non-interactive sessions). Confirming with `y` / `yes` permanently deletes:

- `${XDG_CONFIG_HOME:-~/.config}/{Antigravity,antigravity,antigravity-hub}`
- `${XDG_CACHE_HOME:-~/.cache}/{Antigravity,antigravity,antigravity-hub}`
- `${XDG_DATA_HOME:-~/.local/share}/{Antigravity,antigravity,antigravity-hub}`
- `${XDG_STATE_HOME:-~/.local/state}/{Antigravity,antigravity,antigravity-hub}`
- `~/.antigravity`
- `~/.gemini/antigravity`

> [!TIP]
> Press **Enter** (or `N`) at the prompt if you want to remove or reinstall the application while keeping your settings and local data.

## Troubleshooting

- **`antigravity: command not found` after installation**
  Open a new terminal session (or source your shell rc file) so that `~/.local/bin` is loaded into `PATH`.
- **`Existing unmanaged file found: ...`**
  A file not created by this installer already exists at `~/.local/bin/antigravity`, `~/.local/bin/antigravity-update`, or `antigravity-app.desktop`. Rename, back up, or remove the conflicting file before retrying.
- **`Installed version is newer. Downgrade cancelled.`**
  The local build is newer than the version currently advertised by the release feed. Run `antigravity-update --force` only if you intentionally want to replace it.
- **`Another installation or update is running.`**
  Another instance of the installer/updater holds `~/.local/opt/antigravity-hub/.lock`. Wait for it to finish before running again.
- **Disable colors or animated progress UI**
  Run with `NO_COLOR=1 bash install-antigravity.sh` to disable colors, or `TERM=dumb bash install-antigravity.sh` for plain-text output.
