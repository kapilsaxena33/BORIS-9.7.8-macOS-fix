#!/bin/bash
# Installs BORIS 9.7.8 with the macOS mpv IPC crash fix and creates BORIS.app.
#
# Run it in Terminal with one line:
#   /bin/bash -c "$(curl -fsSL https://raw.githubusercontent.com/kapilsaxena33/BORIS-9.7.8-macOS-fix/main/install.sh)"
# or, from a downloaded copy of this repository:
#   bash install.sh
#
# Optional settings (environment variables):
#   BORIS_ENV       folder for BORIS's Python environment  (default: ~/boris-macos-fix-env)
#   BORIS_APPS_DIR  where BORIS.app is created              (default: /Applications, else ~/Applications)
#   BORIS_REF       branch or tag to download from GitHub   (default: main)

set -euo pipefail

REPO="kapilsaxena33/BORIS-9.7.8-macOS-fix"
REF="${BORIS_REF:-main}"
ENV_DIR="${BORIS_ENV:-$HOME/boris-macos-fix-env}"
MARKER="boris-macos-fix launcher"
FIX_CHECK="client.settimeout(5)"   # a line that only the fixed ipc_mpv.py contains

say()  { printf '\n==> %s\n' "$*"; }
fail() { printf '\n!! %s\n' "$*" >&2; exit 1; }

[ "$(uname -s)" = "Darwin" ] || fail "This installer is for macOS."

# Homebrew lives in /opt/homebrew (Apple silicon) or /usr/local (Intel)
export PATH="/opt/homebrew/bin:/usr/local/bin:$HOME/.local/bin:$PATH"

# ---------------------------------------------------------------------------
say "1/5  Checking Homebrew, mpv, FFmpeg and uv"
command -v brew >/dev/null 2>&1 || fail "Homebrew is needed. Install it from https://brew.sh, then run this installer again."
missing=""
for t in mpv ffmpeg uv; do
  command -v "$t" >/dev/null 2>&1 || missing="$missing $t"
done
if [ -n "$missing" ]; then
  echo "    installing with Homebrew:$missing"
  # shellcheck disable=SC2086
  brew install $missing
fi
for t in mpv ffmpeg uv; do
  command -v "$t" >/dev/null 2>&1 || fail "$t is still missing after 'brew install' - stopping."
  printf '    %-7s %s\n' "$t" "$(command -v "$t")"
done

# ---------------------------------------------------------------------------
say "2/5  Getting BORIS 9.7.8 with the macOS fix"
SCRIPT_DIR=""
if [ -n "${BASH_SOURCE[0]:-}" ] && [ -f "${BASH_SOURCE[0]}" ]; then
  SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
fi
if [ -n "$SCRIPT_DIR" ] && [ -f "$SCRIPT_DIR/pyproject.toml" ] && [ -f "$SCRIPT_DIR/boris/core.py" ]; then
  SRC="$SCRIPT_DIR"
  echo "    using the files in $SRC"
else
  TMP_DIR="$(mktemp -d)"
  trap 'rm -rf "$TMP_DIR"' EXIT
  URL="https://github.com/$REPO/archive/$REF.tar.gz"
  echo "    downloading $URL"
  curl -fsSL "$URL" | tar -xz -C "$TMP_DIR" || fail "Download failed - check your internet connection."
  SRC="$(find "$TMP_DIR" -mindepth 1 -maxdepth 1 -type d | head -n 1)"
fi
grep -qF "$FIX_CHECK" "$SRC/boris/ipc_mpv.py" || fail "These BORIS files do not contain the fix - stopping."

# ---------------------------------------------------------------------------
say "3/5  Python environment: $ENV_DIR"
if [ -x "$ENV_DIR/bin/python" ]; then
  echo "    already exists - reusing it"
else
  uv venv --python 3.12 "$ENV_DIR"
fi

# ---------------------------------------------------------------------------
say "4/5  Installing BORIS and its dependencies (the first time takes a few minutes)"
uv pip install --python "$ENV_DIR/bin/python" --reinstall-package boris-behav-obs "$SRC"
VERSION="$("$ENV_DIR/bin/python" -c 'import importlib.metadata as m; print(m.version("boris-behav-obs"))')"
SITE="$("$ENV_DIR/bin/python" -c 'import sysconfig; print(sysconfig.get_paths()["purelib"])')"
grep -qF "$FIX_CHECK" "$SITE/boris/ipc_mpv.py" || fail "The installed BORIS does not contain the fix - stopping."
[ -x "$ENV_DIR/bin/boris-behav-obs" ] || fail "boris-behav-obs was not installed - stopping."
echo "    installed boris-behav-obs $VERSION"

# ---------------------------------------------------------------------------
say "5/5  Creating BORIS.app"
if [ -n "${BORIS_APPS_DIR:-}" ]; then
  APPS="$BORIS_APPS_DIR"
elif [ -w /Applications ]; then
  APPS="/Applications"
else
  APPS="$HOME/Applications"
fi
mkdir -p "$APPS"
APP="$APPS/BORIS.app"
if [ -e "$APP" ] && ! grep -qsF "$MARKER" "$APP/Contents/MacOS/launcher"; then
  APP="$APPS/BORIS 9.7.8 fix.app"
  echo "    $APPS/BORIS.app already exists and was not made by this installer - leaving it alone"
  if [ -e "$APP" ] && ! grep -qsF "$MARKER" "$APP/Contents/MacOS/launcher"; then
    fail "$APP also exists - move it away and run the installer again."
  fi
fi
APP_NAME="$(basename "$APP" .app)"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"

{
  echo '#!/bin/bash'
  echo "# $MARKER - starts BORIS 9.7.8 with the macOS mpv IPC fix"
  echo "# Made by install.sh from https://github.com/$REPO"
  printf 'BORIS_BIN=%q\n' "$ENV_DIR/bin/boris-behav-obs"
  cat <<'LAUNCHER'
LOG="$HOME/Library/Logs/BORIS.log"

# Apps started from Finder do not get the Homebrew PATH; BORIS needs mpv and ffmpeg from it
export PATH="/opt/homebrew/bin:/usr/local/bin:$PATH"

alert() {
  /usr/bin/osascript -e "display alert \"BORIS could not start\" message \"$1\" as critical" >/dev/null 2>&1
}

if [ ! -x "$BORIS_BIN" ]; then
  alert "BORIS was not found at $BORIS_BIN. Run the BORIS installer again."
  exit 1
fi
for tool in mpv ffmpeg; do
  if ! command -v "$tool" >/dev/null 2>&1; then
    alert "$tool was not found. Install it with Homebrew:  brew install $tool"
    exit 1
  fi
done

mkdir -p "$(dirname "$LOG")"
echo "=== BORIS started $(date '+%Y-%m-%d %H:%M:%S')" >> "$LOG"
cd "$HOME"
exec "$BORIS_BIN" "$@" >> "$LOG" 2>&1
LAUNCHER
} > "$APP/Contents/MacOS/launcher"
chmod 755 "$APP/Contents/MacOS/launcher"

if [ -f "$SRC/install/boris.icns" ]; then
  cat "$SRC/install/boris.icns" > "$APP/Contents/Resources/boris.icns"
fi

cat > "$APP/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>CFBundleName</key><string>$APP_NAME</string>
  <key>CFBundleDisplayName</key><string>$APP_NAME</string>
  <key>CFBundleIdentifier</key><string>io.github.kapilsaxena33.boris-macos-fix</string>
  <key>CFBundleShortVersionString</key><string>9.7.8</string>
  <key>CFBundleVersion</key><string>$VERSION</string>
  <key>CFBundleGetInfoString</key><string>BORIS 9.7.8 with the macOS mpv IPC fix</string>
  <key>CFBundleExecutable</key><string>launcher</string>
  <key>CFBundleIconFile</key><string>boris</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>NSHighResolutionCapable</key><true/>
</dict>
</plist>
PLIST
touch "$APP"
LSREGISTER="/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister"
[ -x "$LSREGISTER" ] && "$LSREGISTER" -f "$APP" >/dev/null 2>&1 || true

cat <<DONE

==> Done.
    App:          $APP
    BORIS:        boris-behav-obs $VERSION in $ENV_DIR
    Log file:     ~/Library/Logs/BORIS.log
    Open BORIS from Launchpad, Spotlight or the Applications folder.

    To uninstall, delete "$APP" and the folder $ENV_DIR
DONE
