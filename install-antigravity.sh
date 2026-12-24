#!/usr/bin/env bash
# antigravity-hub-user-installer-v1
#
# Google Antigravity 2.x Installer & Updater
# Linux x86_64 / ARM64
#
# Installation:
#   bash install-antigravity.sh
#
# Update:
#   antigravity-update
#
# Uninstall:
#   antigravity-update --uninstall
#

set -euo pipefail
# ============================================================
# Antigravity — Terminal UI
# ============================================================

if [[ -n ${AG_UI_DIR:-} && ${AG_UI_CHILD:-} == 1 ]]; then

    # Capture download information without the native curl bar.
    curl() {
        if [[ ${!#} == */Antigravity.tar.gz ]]; then
            local out="" arg

            for arg in "$@"; do
                if [[ $arg == */Antigravity.tar.gz &&
                      $arg != http* ]]; then
                    out="$arg"
                fi
            done

            printf '%s' "$out" > "$AG_UI_DIR/path"

            command curl "$@" \
                -sS \
                -D "$AG_UI_DIR/headers"
        else
            command curl "$@"
        fi
    }

elif [[ -t 1 && -t 2 &&
        -f "${BASH_SOURCE[0]:-}" &&
        ${TERM:-dumb} != dumb &&
        $# -le 1 &&
        ${1:-install} =~ ^(install|--force)$ ]] &&
     command -v python3 >/dev/null; then

    exec python3 - "$0" "$@" <<'PY'
import os
import sys
import re
import time
import signal
import shutil
import tempfile
import subprocess

from pathlib import Path
from collections import deque

# ============================================================
# Theme
# ============================================================

BLUE   = "4285F4"
RED    = "EA4335"
YELLOW = "FBBC05"
GREEN  = "34A853"
GRAY   = "818A99"
WHITE  = "E8EAED"

GOOGLE = [BLUE, RED, YELLOW, GREEN]

SPINNER = "⠋⠙⠹⠸⠼⠴⠦⠧⠇⠏"

HIDE_CURSOR = "\033[?25l"
SHOW_CURSOR = "\033[?25h"
RESET = "\033[0m"

FPS = 10

def color(text, rgb):
    if os.environ.get("NO_COLOR"):
        return text

    r, g, b = bytes.fromhex(rgb)

    return f"\033[38;2;{r};{g};{b}m{text}{RESET}"


def bold(text):
    if os.environ.get("NO_COLOR"):
        return text

    return f"\033[1m{text}{RESET}"


# ============================================================
# Installation state
# ============================================================

labels = [
    "Checking system requirements",
    "Detecting architecture",
    "Fetching latest release",
    "Downloading Antigravity",
    "Extracting application",
    "Installing shell launcher",
    "Installing updater",
    "Creating desktop shortcut",
    "Configuring shell",
]

step = 0
version = ""
arch = ""
rows = 0

done = set()

skipped = False
downloading = False

samples = deque()
logs = deque(maxlen=10)

start = time.monotonic()


def readfile(name):
    try:
        return (folder / name).read_text(
            errors="replace"
        )
    except OSError:
        return ""


# ============================================================
# Download statistics
# ============================================================

def format_time(seconds):
    seconds = max(0, int(seconds + 0.5))

    if seconds < 60:
        return f"{seconds}s"

    minutes, seconds = divmod(seconds, 60)

    if minutes < 60:
        return f"{minutes}m {seconds:02d}s"

    hours, minutes = divmod(minutes, 60)

    return f"{hours}h {minutes:02d}m"


def download_progress(now, width):
    path = readfile("path")

    try:
        size = Path(path).stat().st_size if path else 0
    except OSError:
        size = 0

    headers = readfile("headers")

    lengths = re.findall(
        r"(?im)^content-length:\s*(\d+)",
        headers
    )

    total = int(lengths[-1]) if lengths else 0

    if samples and size < samples[-1][1]:
        samples.clear()

    samples.append((now, size))

    while len(samples) > 2 and now - samples[0][0] > 2:
        samples.popleft()

    elapsed = now - samples[0][0]

    speed = (
        (size - samples[0][1]) / elapsed
        if elapsed > 0.3 else 0
    )

    mib = 1024 ** 2

    max_text = max(0, width - 6)

    if not total or size > total:
        if size == 0:
            msg = "Connecting to Google Cloud Storage…"
            return [
                "     " + color(msg[:max_text], GRAY),
                ""
            ]

        stats = (
            f"{size / mib:.1f} MiB"
            f"   {speed / mib:.1f} MiB/s"
        )

        return [
            "     " + color(stats[:max_text], GRAY),
            ""
        ]

    progress = min(1.0, size / total)

    # Responsive progress bar.

    length = min(40, width - 15)

    filled = int(progress * length)

    bar = ""

    for i in range(filled):
        section = min(3, i * 4 // length)
        bar += color("━", GOOGLE[section])

    if filled < length:
        section = min(3, filled * 4 // length)

        bar += color("╸", GOOGLE[section])
        bar += color("─" * (length - filled - 1), GRAY)

    percent = color(
        f"{progress * 100:5.1f}%",
        WHITE
    )

    eta = ""

    if speed > 0:
        remaining = format_time(
            (total - size) / speed
        )

        eta = f"   {remaining} remaining"

    stats = (
        f"{size / mib:.1f} / {total / mib:.1f} MiB"
        f"   {speed / mib:.1f} MiB/s"
        f"{eta}"
    )

    return [
        "     " + bar + "  " + percent,
        "     " + color(stats[:max_text], GRAY)
    ]


# ============================================================
# Interface rendering
# ============================================================

def draw(failed=False):
    global rows

    now = time.monotonic()

    width, height = shutil.get_terminal_size()

    tick = int((now - start) * FPS)

    spinner = SPINNER[tick % len(SPINNER)]

    active_icon = (
        color("×", RED)
        if failed else color(spinner, BLUE)
    )

    lines = []

    # Compact mode.

    if width < 54 or height < 18:
        label = labels[min(step, len(labels) - 1)]

        if step == len(labels):
            active_icon = color("✓", GREEN)
            label = "Installation completed"

        lines.append(
            active_icon + " " + label[:max(0, width - 4)]
        )

        if downloading and not failed and width >= 30 and height >= 5:
            lines.extend(
                download_progress(now, width)
            )

    else:
        # Header.

        title = (
            "  "
            + color("◆", BLUE)
            + " "
            + bold("Antigravity")
        )

        subtitle = "Linux Installer"

        if version:
            subtitle += f" · v{version}"

        lines.append(title)
        lines.append("    " + color(subtitle, GRAY))
        lines.append("")

        # Installation steps.

        for i, label in enumerate(labels):
            detail = {
                1: arch,
                2: version,
            }.get(i, "")

            if skipped and i in (3, 4):
                detail = "up to date"

            if i == step and failed:
                icon = active_icon
                text = color(f"{label:32}", RED)

            elif i in done or step == len(labels):
                icon = color("✓", GREEN)
                text = f"{label:32}"

            elif i == step:
                icon = active_icon
                text = color(f"{label:32}", BLUE)

            else:
                icon = color("○", GRAY)
                text = color(f"{label:32}", GRAY)

            lines.append(
                "  "
                + icon
                + "  "
                + text
                + color(detail, GRAY)
            )

            # Reserve space for the progress indicator.

            if i == 3 and step <= 3 and not skipped:
                lines.append("")

                if downloading and not failed:
                    lines.extend(
                        download_progress(now, width)
                    )
                else:
                    lines.extend(["", ""])

                lines.append("")

    # Redraw the existing panel.

    move = (
        f"\033[{rows - 1}A"
        if rows > 1 else ""
    )

    frame = (
        "\r"
        + move
        + "\n".join(
            line + "\033[K"
            for line in lines
        )
        + "\033[J"
    )

    sys.stdout.write(frame)
    sys.stdout.flush()

    rows = len(lines)


# ============================================================
# Installer event processing
# ============================================================

def parse(line):
    global step, version, arch, skipped, downloading

    line = line.strip()

    if not line:
        return

    logs.append(line)

    if "Platform: " in line:
        done.update([0, 1])
        arch = os.uname().machine
        step = 2

    if "Latest:" in line:
        done.add(2)
        version = line.split()[-1].split("-")[0]

    if "Downloading Antigravity" in line:
        step = 3
        downloading = True

    if "Extracting archive" in line:
        done.add(3)
        downloading = False
        step = 4

    if "already up to date" in line:
        done.update([3, 4])
        downloading = False
        skipped = True
        step = 5

    if "Installing shell launcher" in line:
        done.add(4)
        step = 5

    if "Installing updater" in line:
        done.add(5)
        step = 6

    if "Installing application icon" in line or \
       "Installing desktop entry" in line:

        done.add(6)
        step = 7

    if "Desktop entry installed" in line:
        done.add(7)
        step = 8

    if "Configuring shell PATH" in line:
        step = 8

    if "PATH configured" in line:
        done.add(8)


# ============================================================
# Interrupt handling
# ============================================================

def cancel(*args):
    raise KeyboardInterrupt


signal.signal(signal.SIGTERM, cancel)
signal.signal(signal.SIGHUP, cancel)


# ============================================================
# Run installer
# ============================================================

with tempfile.TemporaryDirectory() as tmp:
    folder = Path(tmp)

    env = dict(
        os.environ,
        AG_UI_CHILD="1",
        AG_UI_DIR=tmp
    )

    logfile = folder / "log"
    line_buf = ""

    def drain_log(flush_partial=False):
        global line_buf
        chunk = log.read()
        if chunk:
            line_buf += chunk
            while "\n" in line_buf:
                line, line_buf = line_buf.split("\n", 1)
                parse(line)
        if flush_partial and line_buf:
            parse(line_buf)
            line_buf = ""

    with open(logfile, "wb") as output, \
         open(logfile, errors="replace") as log:

        proc = subprocess.Popen(
            ["bash", *sys.argv[1:]],
            env=env,
            stdout=output,
            stderr=output,
            start_new_session=True
        )

        try:
            print(
                HIDE_CURSOR,
                end="",
                flush=True
            )

            while proc.poll() is None:
                drain_log()

                draw()

                time.sleep(1 / FPS)

            drain_log(flush_partial=True)

            if proc.returncode == 0:
                step = len(labels)

            draw(
                failed=bool(proc.returncode)
            )
            print()

        except KeyboardInterrupt:
            print(
                "\n\n  "
                + color("!", YELLOW)
                + "  Installation cancelled."
            )

            sys.exit(130)

        finally:
            sys.stdout.write(RESET + SHOW_CURSOR)
            sys.stdout.flush()

            if proc.poll() is None:
                old_int = signal.signal(signal.SIGINT, signal.SIG_IGN)
                old_term = signal.signal(signal.SIGTERM, signal.SIG_IGN)
                try:
                    try:
                        os.killpg(
                            proc.pid,
                            signal.SIGTERM
                        )
                    except ProcessLookupError:
                        pass

                    try:
                        proc.wait(timeout=5)
                    except subprocess.TimeoutExpired:
                        try:
                            os.killpg(
                                proc.pid,
                                signal.SIGKILL
                            )
                        except ProcessLookupError:
                            pass
                        proc.wait(timeout=5)
                finally:
                    signal.signal(signal.SIGINT, old_int)
                    signal.signal(signal.SIGTERM, old_term)

    # Error screen.

    if proc.returncode:
        print()
        print(
            "  "
            + color("×", RED)
            + "  Installation failed."
        )

        print()

        for line in logs:
            print("     " + line)

        print()

        sys.exit(proc.returncode)

    # Success screen.

    duration = time.monotonic() - start

    print()

    if skipped:
        message = "Antigravity is up to date."
    else:
        message = "Installation completed successfully!"

    print(
        "  "
        + color("✓", GREEN)
        + "  "
        + bold(message)
    )

    print(
        "     "
        + color(
            f"Finished in {duration:.1f}s",
            GRAY
        )
    )

    print()

    print(
        "     "
        + color("$", BLUE)
        + " antigravity"
    )

    print(
        "     "
        + color("$", BLUE)
        + " antigravity-update"
    )

    print()

    bindir = str(Path.home() / ".local/bin")
    path_entries = [
        p.rstrip("/") for p in os.environ.get("PATH", "").split(":") if p
    ]

    if bindir.rstrip("/") not in path_entries:
        print(
            "  "
            + color("!", YELLOW)
            + "  Restart your terminal to apply PATH changes."
        )

        print()
PY

fi
umask 022

# ============================================================
# Configuration
# ============================================================

APP_NAME="Antigravity"

INSTALL_DIR="$HOME/.local/opt/antigravity-hub"
BIN_DIR="$HOME/.local/bin"
DESKTOP_DIR="${XDG_DATA_HOME:-$HOME/.local/share}/applications"

CURRENT_DIR="$INSTALL_DIR/current"
DESKTOP_FILE="$DESKTOP_DIR/antigravity-app.desktop"
LEGACY_DESKTOP_FILE="$DESKTOP_DIR/antigravity.desktop"
ICON_FILE="$INSTALL_DIR/antigravity.png"

API_URL="https://antigravity-hub-auto-updater-974169037036.us-central1.run.app/releases"

RELEASES_URL="https://antigravity.google/releases/"

DOWNLOAD_URL="https://storage.googleapis.com/antigravity-public/antigravity-hub"


MARKER="antigravity-hub-user-installer-v1"

MODE="${1:-install}"

# ============================================================
# Output
# ============================================================

if [[ -t 1 && -z "${NO_COLOR:-}" ]]; then
    RED=$'\033[0;31m'
    GREEN=$'\033[0;32m'
    YELLOW=$'\033[0;33m'
    BLUE=$'\033[0;34m'
    RESET=$'\033[0m'
else
    RED=""
    GREEN=""
    YELLOW=""
    BLUE=""
    RESET=""
fi

info() {
    printf '%s[INFO]%s %s\n' "$BLUE" "$RESET" "$*"
}

success() {
    printf '%s[OK]%s %s\n' "$GREEN" "$RESET" "$*"
}

warn() {
    printf '%s[WARN]%s %s\n' "$YELLOW" "$RESET" "$*" >&2
}

die() {
    printf '%s[ERROR]%s %s\n' "$RED" "$RESET" "$*" >&2
    exit 1
}

# ============================================================
# Arguments
# ============================================================

case "$MODE" in
    install|--check|--force|--uninstall)
        ;;

    -h|--help)
        cat <<'EOF'
Google Antigravity 2.x Installer

Usage:
  bash install-antigravity.sh
  antigravity-update
  antigravity-update --check
  antigravity-update --force
  antigravity-update --uninstall

Options:
  --check      Check for updates without installing
  --force      Force reinstall the latest release
  --uninstall  Remove Antigravity (prompts before deleting user data)
  --help       Show this help
EOF
        exit 0
        ;;

    *)
        die "Unknown argument: $MODE. Use --help."
        ;;
esac

(( $# <= 1 )) || die "Too many arguments."

# ============================================================
# Environment checks
# ============================================================

if (( EUID == 0 )); then
    die "Run this installer as a regular user without sudo."
fi

if [[ "$(uname -s)" != "Linux" ]]; then
    die "Only Linux is supported."
fi

# ============================================================
# Uninstall
# ============================================================

uninstall_antigravity() {
    [[ -n "${HOME:-}" && "$HOME" != "/" ]] ||
        die "Invalid HOME directory."

    local removed=0
    local removed_traces=0
    local kept_traces=0
    local remove_traces=0
    local lock_open=0
    local path rc_file fish_rc reply=""
    local config_home="${XDG_CONFIG_HOME:-$HOME/.config}"
    local cache_home="${XDG_CACHE_HOME:-$HOME/.cache}"
    local data_home="${XDG_DATA_HOME:-$HOME/.local/share}"
    local state_home="${XDG_STATE_HOME:-$HOME/.local/state}"
    local -a existing_traces=()

    printf '\n'
    printf '%sGoogle Antigravity 2.x Uninstaller%s\n' "$RED" "$RESET"
    printf '%s\n\n' '----------------------------------------'

    if [[ -d "$INSTALL_DIR" && ! -L "$INSTALL_DIR" ]] &&
        command -v flock >/dev/null 2>&1; then
        exec 9>"$INSTALL_DIR/.lock"
        lock_open=1
        if ! flock -n 9; then
            exec 9>&-
            die "Another installation or update is running."
        fi
    fi

    # Detect existing application data, config, cache, and state directories.
    for path in \
        "$config_home/Antigravity" \
        "$config_home/antigravity" \
        "$config_home/antigravity-hub" \
        "$cache_home/Antigravity" \
        "$cache_home/antigravity" \
        "$cache_home/antigravity-hub" \
        "$data_home/Antigravity" \
        "$data_home/antigravity" \
        "$data_home/antigravity-hub" \
        "$state_home/Antigravity" \
        "$state_home/antigravity" \
        "$state_home/antigravity-hub" \
        "$HOME/.antigravity" \
        "$HOME/.gemini/antigravity"
    do
        if [[ -e "$path" || -L "$path" ]]; then
            existing_traces+=("$path")
        fi
    done

    if (( ${#existing_traces[@]} > 0 )); then
        warn "Found configuration, cache, and user data directories:"
        for path in "${existing_traces[@]}"; do
            printf '  %s\n' "$path"
        done
        printf '\n'

        if [[ -t 0 ]]; then
            printf '%sAlso remove these configuration and user data directories? [y/N]: %s' "$YELLOW" "$RESET"
            if read -r reply; then
                case "$reply" in
                    [yY]|[yY][eE][sS])
                        remove_traces=1
                        ;;
                esac
            fi
            printf '\n'
        else
            info "Non-interactive session; keeping configuration and user data."
        fi
    fi

    # Remove managed launcher and desktop entry.
    for path in \
        "$BIN_DIR/antigravity" \
        "$DESKTOP_FILE"
    do
        if [[ -e "$path" || -L "$path" ]]; then
            if [[ -f "$path" && ! -L "$path" ]] &&
                grep -Fq "$MARKER" "$path"; then
                rm -f -- "$path"
                info "Removed: $path"
                removed=1
            else
                warn "Skipped unmanaged file: $path"
            fi
        fi
    done

    # Clean up legacy managed desktop entry without touching unrelated files.
    if [[ -f "$LEGACY_DESKTOP_FILE" && ! -L "$LEGACY_DESKTOP_FILE" ]] &&
        grep -Fq "$MARKER" "$LEGACY_DESKTOP_FILE"; then
        rm -f -- "$LEGACY_DESKTOP_FILE"
        info "Removed: $LEGACY_DESKTOP_FILE"
        removed=1
    fi

    # Remove application installation directory.
    if (( lock_open == 1 )); then
        exec 9>&-
        lock_open=0
    fi

    if [[ -e "$INSTALL_DIR" || -L "$INSTALL_DIR" ]]; then
        rm -rf -- "$INSTALL_DIR"
        info "Removed: $INSTALL_DIR"
        removed=1
    fi

    # Remove application data, config, cache, and state traces if confirmed.
    if (( ${#existing_traces[@]} > 0 )); then
        if (( remove_traces == 1 )); then
            for path in "${existing_traces[@]}"; do
                if [[ -e "$path" || -L "$path" ]]; then
                    rm -rf -- "$path"
                    info "Removed data: $path"
                    removed=1
                    removed_traces=1
                fi
            done
        else
            kept_traces=1
            info "Kept configuration and user data."
        fi
    fi

    # Clean PATH entries from shell rc files.
    for rc_file in \
        "$HOME/.bashrc" \
        "${ZDOTDIR:-$HOME}/.zshrc" \
        "$HOME/.profile"
    do
        if [[ -f "$rc_file" ]] && grep -Fq "# $MARKER" "$rc_file" 2>/dev/null; then
            if command -v python3 >/dev/null 2>&1; then
                if python3 - "$rc_file" "$MARKER" <<'PY'
import os
import re
import sys
import tempfile
from pathlib import Path

rc_path = Path(sys.argv[1])
if rc_path.is_symlink():
    rc_path = rc_path.resolve()

marker = sys.argv[2]
text = rc_path.read_text(encoding="utf-8", errors="surrogateescape")

pattern = re.compile(
    r'\n?# ' + re.escape(marker) + r'\n'
    r'case ":\$PATH:" in\n'
    r'    \*":\$HOME/\.local/bin:"\*\) ;;\n'
    r'    \*\) export PATH="\$HOME/\.local/bin:\$PATH" ;;\n'
    r'esac\n?'
)

new_text, count = pattern.subn("", text)
if count == 0:
    sys.exit(2)

mode = rc_path.stat().st_mode & 0o7777
fd, tmp_name = tempfile.mkstemp(dir=rc_path.parent, prefix=".antigravity-rc.")
try:
    with os.fdopen(fd, "w", encoding="utf-8", errors="surrogateescape") as f:
        f.write(new_text)
    os.chmod(tmp_name, mode)
    os.replace(tmp_name, rc_path)
except Exception:
    try:
        os.unlink(tmp_name)
    except OSError:
        pass
    raise
PY
                then
                    info "Cleaned PATH entry from: $rc_file"
                    removed=1
                else
                    warn "Could not automatically clean # $MARKER block in $rc_file; please remove it manually."
                fi
            else
                warn "python3 not found; please remove # $MARKER block from $rc_file manually."
            fi
        fi
    done

    # Clean fish conf.d entry.
    fish_rc="${XDG_CONFIG_HOME:-$HOME/.config}/fish/conf.d/antigravity.fish"
    if [[ -f "$fish_rc" && ! -L "$fish_rc" ]] && grep -Fq "# $MARKER" "$fish_rc" 2>/dev/null; then
        rm -f -- "$fish_rc"
        info "Removed: $fish_rc"
        removed=1
    fi

    # Refresh desktop database.
    if command -v update-desktop-database >/dev/null 2>&1 && [[ -d "$DESKTOP_DIR" ]]; then
        update-desktop-database "$DESKTOP_DIR" >/dev/null 2>&1 || true
    fi

    # Remove updater last (safe even when invoked as antigravity-update).
    if [[ -e "$BIN_DIR/antigravity-update" || -L "$BIN_DIR/antigravity-update" ]]; then
        if [[ -f "$BIN_DIR/antigravity-update" && ! -L "$BIN_DIR/antigravity-update" ]] &&
            grep -Fq "$MARKER" "$BIN_DIR/antigravity-update"; then
            rm -f -- "$BIN_DIR/antigravity-update"
            info "Removed: $BIN_DIR/antigravity-update"
            removed=1
        else
            warn "Skipped unmanaged file: $BIN_DIR/antigravity-update"
        fi
    fi

    printf '\n'
    if (( removed == 1 && removed_traces == 1 )); then
        success "Google Antigravity and its user data have been removed."
    elif (( removed == 1 && kept_traces == 1 )); then
        success "Google Antigravity has been removed (configuration and user data kept)."
    elif (( removed == 1 )); then
        success "Google Antigravity has been removed."
    elif (( kept_traces == 1 )); then
        info "Google Antigravity is not installed (configuration and user data kept)."
    else
        info "Google Antigravity is not installed (nothing to remove)."
    fi
}

if [[ "$MODE" == "--uninstall" ]]; then
    uninstall_antigravity
    exit 0
fi

case "$(uname -m)" in
    x86_64|amd64)
        PLATFORM="linux-x64"
        ;;

    aarch64|arm64)
        PLATFORM="linux-arm"
        ;;

    *)
        die "Unsupported architecture: $(uname -m)"
        ;;
esac

for cmd in curl python3 tar gzip flock readlink mktemp install; do
    command -v "$cmd" >/dev/null 2>&1 ||
        die "Missing dependency: $cmd"
done

if [[ -z "${BASH_SOURCE[0]:-}" || ! -f "${BASH_SOURCE[0]}" ]]; then
    die "Download the script first and run it as a file: bash install-antigravity.sh"
fi

SCRIPT_PATH="$(readlink -f -- "${BASH_SOURCE[0]}")"

# ============================================================
# HTTP client
# ============================================================

fetch() {
    curl -q \
        --proto '=https' \
        --fail \
        --location \
        --connect-timeout 15 \
        --retry 3 \
        --retry-delay 2 \
        "$@"
}

# ============================================================
# Release detection
# ============================================================

get_latest_release() {
    fetch -sS --max-time 30 "$1" |
        python3 -c '
import html
import json
import re
import sys

raw = sys.stdin.read()

if sys.argv[1] == "page":
    match = re.search(
        r"""data-fallback-antigravity="([^"]+)""" ,
        raw
    )

    if not match:
        sys.exit(1)

    raw = html.unescape(match[1])

try:
    data = json.loads(raw)

    if isinstance(data, dict):
        data = data.get("versions")

    if not isinstance(data, list):
        sys.exit(1)

    releases = {}

    for item in data:
        if not isinstance(item, dict):
            continue

        version = str(item.get("version", ""))
        execution_id = str(item.get("execution_id", ""))

        if not re.fullmatch(r"2\.[0-9]+\.[0-9]+", version):
            continue

        if not re.fullmatch(r"[0-9]+", execution_id):
            continue

        key = (*map(int, version.split(".")), int(execution_id))

        releases[key] = version + "-" + execution_id

    if not releases:
        sys.exit(1)

    print(releases[max(releases)])

except (ValueError, TypeError):
    sys.exit(1)
' "$2"
}

# ============================================================
# Application binary detection
# ============================================================

find_app_binary() {
    local dir="$1"
    local candidate

    for candidate in antigravity-app antigravity; do
        if [[ -f "$dir/$candidate" && -x "$dir/$candidate" && ! -L "$dir/$candidate" ]]; then
            printf '%s\n' "$dir/$candidate"
            return 0
        fi
    done

    return 1
}

# ============================================================
# Initialization
# ============================================================

printf '\n'
printf '%sGoogle Antigravity 2.x Installer%s\n' "$GREEN" "$RESET"
printf '%s\n\n' '----------------------------------------'

info "Platform: $PLATFORM"

if [[ "$MODE" != "--check" ]]; then
    mkdir -p "$INSTALL_DIR" "$BIN_DIR" "$DESKTOP_DIR"

    exec 9>"$INSTALL_DIR/.lock"

    flock -n 9 ||
        die "Another installation or update is running."
fi

info "Checking for the latest release..."

if ! LATEST_BUILD="$(get_latest_release "$API_URL" api)"; then
    warn "Update API unavailable. Trying Google releases page."

    LATEST_BUILD="$(get_latest_release "$RELEASES_URL" page)" ||
        die "Cannot determine the latest Antigravity release."
fi

LATEST_VERSION="${LATEST_BUILD%%-*}"

TARBALL_URL="$DOWNLOAD_URL/$LATEST_BUILD/$PLATFORM/Antigravity.tar.gz"

INSTALLED_BUILD=""
OLD_RELEASE="$(readlink "$CURRENT_DIR" || true)"

if [[ -f "$CURRENT_DIR/.build" ]] &&
      find_app_binary "$CURRENT_DIR" >/dev/null; then
    INSTALLED_BUILD="$(<"$CURRENT_DIR/.build")"
fi

info "Installed: ${INSTALLED_BUILD:-not installed}"
info "Latest:    $LATEST_BUILD"
info "Download:  $TARBALL_URL"

# ============================================================
# Check-only mode
# ============================================================

if [[ "$MODE" == "--check" ]]; then
    if [[ "$INSTALLED_BUILD" == "$LATEST_BUILD/$PLATFORM" ]]; then
        success "Antigravity is up to date."
    else
        info "Latest available version: $LATEST_VERSION"
    fi

    exit 0
fi

# ============================================================
# Prevent overwriting unrelated installations
# ============================================================

for path in \
    "$BIN_DIR/antigravity" \
    "$BIN_DIR/antigravity-update" \
    "$DESKTOP_FILE"
do
    if [[ -e "$path" || -L "$path" ]]; then
        if [[ ! -f "$path" || -L "$path" ]] ||
            ! grep -Fq "$MARKER" "$path"; then

            die "Existing unmanaged file found: $path
Please rename or back up this file before installation."
        fi
    fi
done

# Prevent accidental downgrade.

if [[ -n "$INSTALLED_BUILD" && "$MODE" != "--force" ]]; then
    if ! python3 - "$INSTALLED_BUILD" "$LATEST_BUILD" <<'PY'
import re
import sys

def parse_build(value):
    build = value.split("/", 1)[0]
    match = re.fullmatch(r"([0-9]+(?:\.[0-9]+)*)(?:-([0-9]+))?", build)
    if not match:
        return None
    ver = tuple(int(part) for part in match.group(1).split("."))
    exec_id = int(match.group(2)) if match.group(2) is not None else 0
    return (ver, exec_id)

installed = parse_build(sys.argv[1])
latest = parse_build(sys.argv[2])

if installed is not None and latest is not None and latest < installed:
    sys.exit(1)
PY
    then
        die "Installed version is newer. Downgrade cancelled."
    fi
fi

# ============================================================
# Temporary installation directory
# ============================================================

STAGE="$(mktemp -d "$INSTALL_DIR/.install.XXXXXXXX")"
PUBLISH_TMP=""

cleanup() {
    if [[ -n "${PUBLISH_TMP:-}" && -e "$PUBLISH_TMP" ]]; then
        rm -f -- "$PUBLISH_TMP"
    fi
    if [[ -n "${STAGE:-}" && -d "$STAGE" ]]; then
        rm -rf -- "$STAGE"
    fi
}

trap cleanup EXIT
trap 'exit 1' INT TERM HUP

RELEASE_DIR=""

# ============================================================
# Download and install
# ============================================================

if [[ "$INSTALLED_BUILD" != "$LATEST_BUILD/$PLATFORM" ||
      "$MODE" == "--force" ]]; then

    info "Downloading Antigravity $LATEST_VERSION..."

    fetch \
        --progress-bar \
        --output "$STAGE/Antigravity.tar.gz" \
        "$TARBALL_URL"

    success "Download completed."

    info "Extracting archive..."

    mkdir -p "$STAGE/app"

    tar \
        --no-same-owner \
        --no-same-permissions \
        -xzf "$STAGE/Antigravity.tar.gz" \
        -C "$STAGE/app" \
        --strip-components=1

    if ! find_app_binary "$STAGE/app" >/dev/null; then
        die "Invalid archive: antigravity-app (or antigravity) executable not found."
    fi

    printf '%s\n' "$LATEST_BUILD/$PLATFORM" \
        > "$STAGE/app/.build"

    RELEASE_DIR="release-$LATEST_BUILD-$PLATFORM-${STAGE##*.}"

    info "Installing application..."

    mv -T \
        "$STAGE/app" \
        "$INSTALL_DIR/$RELEASE_DIR"

    # Atomic switch to the new version.

    ln -s "$RELEASE_DIR" "$STAGE/current"

    mv -Tf "$STAGE/current" "$CURRENT_DIR"

    success "Antigravity $LATEST_VERSION installed."

    if [[ -n "$INSTALLED_BUILD" ]]; then
        info "Restart Antigravity to use the new version."
    fi

else
    success "Antigravity is already up to date."
fi

# ============================================================
# Atomic file installation
# ============================================================

publish_file() {
    local source="$1"
    local destination="$2"
    local permissions="$3"

    PUBLISH_TMP="$(mktemp "$destination.XXXXXXXX")"

    install -m "$permissions" "$source" "$PUBLISH_TMP"

    mv -Tf "$PUBLISH_TMP" "$destination"
    PUBLISH_TMP=""
}

# ============================================================
# Shell launcher
# ============================================================

info "Installing shell launcher..."

cat > "$STAGE/launcher" <<'EOF'
#!/usr/bin/env bash
# antigravity-hub-user-installer-v1

APP_DIR="$HOME/.local/opt/antigravity-hub/current"

if [[ -f "$APP_DIR/antigravity-app" && -x "$APP_DIR/antigravity-app" ]]; then
    APP="$APP_DIR/antigravity-app"
elif [[ -f "$APP_DIR/antigravity" && -x "$APP_DIR/antigravity" ]]; then
    APP="$APP_DIR/antigravity"
else
    echo "Antigravity executable not found." >&2
    echo "Run antigravity-update --force" >&2
    exit 1
fi

exec "$APP" "$@"
EOF

publish_file \
    "$STAGE/launcher" \
    "$BIN_DIR/antigravity" \
    755

success "Launcher installed: $BIN_DIR/antigravity"

# ============================================================
# Application updater
# ============================================================

info "Installing updater..."

publish_file \
    "$SCRIPT_PATH" \
    "$BIN_DIR/antigravity-update" \
    755

success "Updater installed: $BIN_DIR/antigravity-update"

# ============================================================
# Application icon
# ============================================================

info "Installing application icon..."

python3 -c '
import base64
import sys
from pathlib import Path

Path(sys.argv[1]).write_bytes(base64.b64decode(sys.stdin.read()))
' "$STAGE/icon.png" <<'ICON_B64'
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
TpfQn33UMwAAAABJRU5ErkJggg==
ICON_B64

publish_file \
    "$STAGE/icon.png" \
    "$ICON_FILE" \
    644

# ============================================================
# Desktop entry
# ============================================================

info "Installing desktop entry..."

APP_BINARY="$(find_app_binary "$CURRENT_DIR")" ||
    die "Antigravity executable not found in $CURRENT_DIR."
APP_ID="${APP_BINARY##*/}"
TARGET_DESKTOP_FILE="$DESKTOP_DIR/$APP_ID.desktop"

if [[ "$TARGET_DESKTOP_FILE" != "$DESKTOP_FILE" &&
      ( -e "$TARGET_DESKTOP_FILE" || -L "$TARGET_DESKTOP_FILE" ) ]]; then
    if [[ ! -f "$TARGET_DESKTOP_FILE" || -L "$TARGET_DESKTOP_FILE" ]] ||
        ! grep -Fq "$MARKER" "$TARGET_DESKTOP_FILE"; then
        die "Existing unmanaged file found: $TARGET_DESKTOP_FILE
Please rename or back up this file before installation."
    fi
fi

python3 - "$BIN_DIR/antigravity" "$ICON_FILE" "$APP_ID" \
    > "$STAGE/$APP_ID.desktop" <<'PY'
import sys

exe, icon, wm_class = sys.argv[1:]

def escape(value):
    return (
        value
        .replace("\\", "\\\\")
        .replace("\n", "\\n")
        .replace("\r", "\\r")
    )

exe = "".join(
    "\\" + c if c in '\\"$`' else c
    for c in exe
).replace("%", "%%")

print(f"""[Desktop Entry]
# antigravity-hub-user-installer-v1
Version=1.0
Type=Application
Name=Antigravity
GenericName=Google Antigravity
Comment=Google Antigravity AI development platform
Exec="{escape(exe)}" %U
Icon={escape(icon)}
Terminal=false
Categories=Development;
Keywords=Google;Antigravity;AI;Agent;
StartupNotify=true
StartupWMClass={escape(wm_class)}""")
PY

publish_file \
    "$STAGE/$APP_ID.desktop" \
    "$TARGET_DESKTOP_FILE" \
    644

if [[ "$TARGET_DESKTOP_FILE" == "$DESKTOP_FILE" ]]; then
    OBSOLETE_DESKTOP_FILE="$LEGACY_DESKTOP_FILE"
else
    OBSOLETE_DESKTOP_FILE="$DESKTOP_FILE"
fi

if [[ -f "$OBSOLETE_DESKTOP_FILE" && ! -L "$OBSOLETE_DESKTOP_FILE" ]] &&
    grep -Fq "$MARKER" "$OBSOLETE_DESKTOP_FILE"; then
    rm -f -- "$OBSOLETE_DESKTOP_FILE"
    info "Removed obsolete desktop entry: $OBSOLETE_DESKTOP_FILE"
fi

if command -v update-desktop-database >/dev/null 2>&1; then
    update-desktop-database "$DESKTOP_DIR" \
        >/dev/null 2>&1 || true
fi

success "Desktop entry installed."

# ============================================================
# Remove obsolete releases
# Keep the current and previous versions.
# ============================================================

if [[ -n "$RELEASE_DIR" ]]; then
    for dir in "$INSTALL_DIR"/release-*; do
        [[ -f "$dir/.build" && ! -L "$dir" ]] || continue

        if [[ "${dir##*/}" == "$OLD_RELEASE" ||
              "$dir" -ef "$CURRENT_DIR" ]]; then
            continue
        fi

        if [[ "${dir##*/}" =~ ^release-2\.[0-9]+\.[0-9]+-[0-9]+-linux-(x64|arm)-[a-zA-Z0-9]+$ ]]; then
            info "Removing obsolete release: ${dir##*/}"
            rm -rf -- "$dir"
        fi
    done
fi

# ============================================================
# Configure PATH
# ============================================================

if [[ ":${PATH:-}:" != *":$BIN_DIR:"* && ":${PATH:-}:" != *":$BIN_DIR/:"* ]]; then
    info "Configuring shell PATH..."

    USER_SHELL="${SHELL:-}"

    case "${USER_SHELL##*/}" in
        bash)
            RC_FILE="$HOME/.bashrc"
            ;;

        zsh)
            RC_FILE="${ZDOTDIR:-$HOME}/.zshrc"
            ;;

        fish)
            RC_FILE="${XDG_CONFIG_HOME:-$HOME/.config}/fish/conf.d/antigravity.fish"
            ;;

        *)
            RC_FILE="$HOME/.profile"
            ;;
    esac

    mkdir -p "$(dirname "$RC_FILE")"

    if ! grep -Fq "# $MARKER" "$RC_FILE" 2>/dev/null; then
        printf '\n# %s\n' "$MARKER" >> "$RC_FILE"

        if [[ "${USER_SHELL##*/}" == "fish" ]]; then
            printf '%s\n' \
                'fish_add_path "$HOME/.local/bin"' \
                >> "$RC_FILE"
        else
            cat >> "$RC_FILE" <<'EOF'
case ":$PATH:" in
    *":$HOME/.local/bin:"*) ;;
    *) export PATH="$HOME/.local/bin:$PATH" ;;
esac
EOF
        fi

        success "PATH configured in $RC_FILE"
    fi

    warn "Restart your terminal to apply PATH changes."
fi

# ============================================================
# Done
# ============================================================

printf '\n'

success "Google Antigravity is ready!"

cat <<EOF

  Version:     $LATEST_VERSION
  Platform:    $PLATFORM
  Location:    $INSTALL_DIR

  Launch:      antigravity
  Update:      antigravity-update
  Check:       antigravity-update --check
  Reinstall:   antigravity-update --force
  Uninstall:   antigravity-update --uninstall

EOF
