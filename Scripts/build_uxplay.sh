#!/bin/bash
set -euo pipefail

UXPLAY_SRC="$SRCROOT/ThirdParty/UxPlay"
UXPLAY_BUILD="$UXPLAY_SRC/build"
UXPLAY_BIN="$UXPLAY_BUILD/uxplay"
UXPLAY_RESOURCE_DIR="$TARGET_BUILD_DIR/$UNLOCALIZED_RESOURCES_FOLDER_PATH"
UXPLAY_RESOURCE_BIN="$UXPLAY_RESOURCE_DIR/uxplay"

find_tool() {
  for candidate in \
    "/opt/homebrew/bin/$1" \
    "/usr/local/bin/$1" \
    "/usr/sbin/$1" \
    "/usr/bin/$1"
  do
    if [ -x "$candidate" ]; then
      printf '%s\n' "$candidate"
      return 0
    fi
  done

  if command -v "$1" >/dev/null 2>&1; then
    command -v "$1"
    return 0
  fi

  return 1
}

CMAKE_BIN="$(find_tool cmake)"
NPROC_BIN="$(find_tool sysctl)"

mkdir -p "$UXPLAY_BUILD"
"$CMAKE_BIN" -S "$UXPLAY_SRC" -B "$UXPLAY_BUILD" -DNO_X11_DEPS=ON
"$CMAKE_BIN" --build "$UXPLAY_BUILD" -j"$( "$NPROC_BIN" -n hw.ncpu )"

mkdir -p "$UXPLAY_RESOURCE_DIR"
cp "$UXPLAY_BIN" "$UXPLAY_RESOURCE_BIN"
chmod +x "$UXPLAY_RESOURCE_BIN"

GST_SCRIPT_SRC="$SRCROOT/Scripts/run_gst_launch.sh"
GST_SCRIPT_DST="$UXPLAY_RESOURCE_DIR/run_gst_launch.sh"
cp "$GST_SCRIPT_SRC" "$GST_SCRIPT_DST"
chmod +x "$GST_SCRIPT_DST"

# Linker-signed helper binaries are killed (SIGKILL / exit 9) when launched from an app bundle.
if CODESIGN_BIN="$(find_tool codesign)"; then
  "$CODESIGN_BIN" --force --sign - "$UXPLAY_RESOURCE_BIN"
  echo "Signed bundled uxplay at $UXPLAY_RESOURCE_BIN"
else
  echo "warning: codesign not found; bundled uxplay may be killed at runtime" >&2
fi
