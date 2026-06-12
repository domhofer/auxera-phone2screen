#!/bin/bash
set -uo pipefail

export PATH="/opt/homebrew/bin:/usr/local/bin:${PATH:-/usr/bin:/bin}"
export GST_PLUGIN_SYSTEM_PATH_1_0="${GST_PLUGIN_SYSTEM_PATH_1_0:-/opt/homebrew/lib/gstreamer-1.0:/usr/local/lib/gstreamer-1.0}"
export GST_PLUGIN_SCANNER="${GST_PLUGIN_SCANNER:-/opt/homebrew/opt/gstreamer/libexec/gstreamer-1.0/gst-plugin-scanner}"
export DYLD_FALLBACK_LIBRARY_PATH="${DYLD_FALLBACK_LIBRARY_PATH:-/opt/homebrew/lib:/opt/homebrew/opt/gstreamer/lib:/opt/homebrew/opt/glib/lib:/usr/local/lib}"
export GST_DEBUG_NO_COLOR=1

GST_BIN=""
if [[ -x /opt/homebrew/bin/gst-launch-1.0 ]]; then
  GST_BIN=/opt/homebrew/bin/gst-launch-1.0
elif [[ -x /usr/local/bin/gst-launch-1.0 ]]; then
  GST_BIN=/usr/local/bin/gst-launch-1.0
else
  echo "gst-launch-1.0 not found on PATH" >&2
  exit 127
fi

# Only redirect stderr to the debug log. stdout (fd=1) must stay on the app pipe for fdsink.
if [[ -n "${PHONE2SCREEN_GST_LOG:-}" ]]; then
  exec "$GST_BIN" "$@" 2>>"$PHONE2SCREEN_GST_LOG"
fi

exec "$GST_BIN" "$@"