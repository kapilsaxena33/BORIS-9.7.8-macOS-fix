#!/bin/bash
# Apply the mpv IPC crash/freeze fix to an existing BORIS 9.7.8 install on macOS.
#
# Usage:  ./apply_patch.sh [path-to-BORIS-venv]        (default: ~/boris-env)
# Undo:   ./apply_patch.sh [path-to-BORIS-venv] --revert
#
# The original files are kept next to the patched ones as core.py.orig / ipc_mpv.py.orig.

set -euo pipefail

ENV_DIR="${1:-$HOME/boris-env}"
MODE="${2:-apply}"
HERE="$(cd "$(dirname "$0")" && pwd)"
PATCH_FILE="$HERE/patches/boris-9.7.8-mpv-ipc-crash-fix.patch"
PY="$ENV_DIR/bin/python"

[ -x "$PY" ] || { echo "!! No Python found at $PY - pass the BORIS environment folder as the first argument"; exit 1; }

VER=$("$PY" -c "import importlib.metadata as m; print(m.version('boris-behav-obs'))" 2>/dev/null || echo "not installed")
if [ "$VER" != "9.7.8" ]; then
  echo "!! boris-behav-obs in $ENV_DIR is '$VER'; this patch is for 9.7.8 only."
  exit 1
fi

SITE=$("$PY" -c "import sysconfig; print(sysconfig.get_paths()['purelib'])")
echo "BORIS 9.7.8 found in $SITE"

if [ "$MODE" = "--revert" ]; then
  patch -p1 -R -d "$SITE" < "$PATCH_FILE"
  echo "Patch removed - original BORIS 9.7.8 files restored."
  exit 0
fi

if patch -p1 -R --dry-run -s -f -d "$SITE" < "$PATCH_FILE" >/dev/null 2>&1; then
  echo "Patch is already applied - nothing to do."
  exit 0
fi

patch -p1 --dry-run -N -d "$SITE" < "$PATCH_FILE" >/dev/null || { echo "!! Patch does not apply cleanly - files were changed by something else"; exit 1; }
patch -p1 -N -b -d "$SITE" < "$PATCH_FILE"
"$PY" -m py_compile "$SITE/boris/core.py" "$SITE/boris/ipc_mpv.py"
echo "Done. Patched files compile; originals saved as *.orig. Restart BORIS."
