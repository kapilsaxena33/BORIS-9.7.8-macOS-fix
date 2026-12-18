#!/bin/bash
# Installs the BORIS-macOS fork (9.15.0.1) NEXT TO the existing BORIS 9.7.8 install.
#   old: ~/boris-env        (left as is)
#   new: ~/boris-macos-env  (new, separate uv environment)
# and creates two launchers in ~/Applications:
#   "BORIS 9.7.8.app"  and  "BORIS-macOS 9.15.app"

SETUP_DIR="$(cd "$(dirname "$0")" && pwd)"
LOG="$SETUP_DIR/setup.log"
exec > >(tee "$LOG") 2>&1

export PATH="$HOME/.local/bin:$HOME/.cargo/bin:/opt/homebrew/bin:/usr/local/bin:$PATH"
OLD_ENV="$HOME/boris-env"
NEW_ENV="$HOME/boris-macos-env"
FORK_COMMIT="7e51d62008f9a3df7b34813fbcbf0f11822d49ec"   # reviewed commit (BORIS-macOS 9.15.0.1)
FORK_URL="https://github.com/dsanmiguel/BORIS-macOS/archive/$FORK_COMMIT.tar.gz"

echo "=== 1. What is already installed on this Mac"
for t in brew uv mpv ffmpeg ffprobe; do printf '  %-8s ' "$t"; command -v "$t" || echo "NOT FOUND"; done
command -v brew   >/dev/null && echo "  $(brew --version | head -1)"
command -v mpv    >/dev/null && echo "  $(mpv --version | head -1)"
command -v ffmpeg >/dev/null && echo "  $(ffmpeg -version | head -1)"
LIBMPV=$(ls /opt/homebrew/lib/libmpv.dylib /usr/local/lib/libmpv.dylib /opt/local/lib/libmpv.dylib 2>/dev/null | head -1)
echo "  libmpv   ${LIBMPV:-NOT FOUND}"

if ! command -v uv >/dev/null; then echo "!! uv not found - stopping"; exit 1; fi
if ! command -v mpv >/dev/null || [ -z "$LIBMPV" ]; then echo "!! mpv / libmpv not found - stopping (needed by both versions)"; exit 1; fi
if ! command -v ffmpeg >/dev/null; then echo "!! ffmpeg not found - stopping"; exit 1; fi

echo; echo "=== 2. New environment $NEW_ENV"
if [ -x "$NEW_ENV/bin/python" ]; then echo "  already exists, reusing it"
else uv venv "$NEW_ENV" --python 3.12 || { echo "!! uv venv failed"; exit 1; }; fi

echo; echo "=== 3. Installing BORIS-macOS (commit ${FORK_COMMIT:0:7})"
uv pip install --python "$NEW_ENV/bin/python" "boris-macos @ $FORK_URL" || { echo "!! install failed"; exit 1; }

echo; echo "=== 4. Launchers in ~/Applications"
make_app() {   # name  bundle-id  version  executable  icon
  local name="$1" bid="$2" ver="$3" exe="$4" icon="$5"
  local app="$HOME/Applications/$name.app"
  mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
  cat > "$app/Contents/MacOS/launcher" <<EOF
#!/bin/bash
# Finder apps do not get the Homebrew PATH: BORIS needs mpv and ffmpeg from it
export PATH="/opt/homebrew/bin:/usr/local/bin:\$PATH"
cd "\$HOME"
exec "$exe" "\$@" >> "\$HOME/Library/Logs/$name.log" 2>&1
EOF
  chmod +x "$app/Contents/MacOS/launcher"
  [ -f "$icon" ] && cp "$icon" "$app/Contents/Resources/boris.icns"
  cat > "$app/Contents/Info.plist" <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>CFBundleName</key><string>$name</string>
  <key>CFBundleDisplayName</key><string>$name</string>
  <key>CFBundleIdentifier</key><string>$bid</string>
  <key>CFBundleShortVersionString</key><string>$ver</string>
  <key>CFBundleExecutable</key><string>launcher</string>
  <key>CFBundleIconFile</key><string>boris</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>NSHighResolutionCapable</key><true/>
</dict></plist>
EOF
  touch "$app"
  echo "  created $app"
}
ICON="$SETUP_DIR/boris.icns"
[ -f "$ICON" ] || curl -fsSL -o "$ICON" "https://raw.githubusercontent.com/dsanmiguel/BORIS-macOS/$FORK_COMMIT/boris/boris_logo_v7.icns" || echo "  (icon not downloaded - launchers will use the default icon)"
make_app "BORIS 9.7.8"       "local.boris.v978"  "9.7.8"    "$OLD_ENV/bin/boris-behav-obs" "$ICON"
make_app "BORIS-macOS 9.15"  "local.boris.macos" "9.15.0.1" "$NEW_ENV/bin/boris-macos"     "$ICON"

echo; echo "=== 5. Checks (import only, no window)"
echo "  old env:"; "$OLD_ENV/bin/python" -c "import boris.core, boris.version as v; print('   BORIS', v.__version__, 'imports OK')"
echo "  new env:"; "$NEW_ENV/bin/python" -c "
import boris.core, boris.version as v, boris.utilities as u
print('   BORIS', v.__version__, 'imports OK')
print('   video mode:', 'mpv IPC (separate windows)' if u.mpv_ipc_mode_required() else 'libmpv inside the BORIS window', '-', getattr(u.mpv, 'sofile', ''))"
echo; echo "=== DONE"
