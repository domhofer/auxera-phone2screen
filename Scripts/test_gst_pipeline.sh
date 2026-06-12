#!/bin/bash
set -euo pipefail

PORT="${1:-59997}"
export PATH="/opt/homebrew/bin:/usr/local/bin:$PATH"
export GST_PLUGIN_SYSTEM_PATH_1_0="${GST_PLUGIN_SYSTEM_PATH_1_0:-/opt/homebrew/lib/gstreamer-1.0}"
export GST_PLUGIN_SCANNER="${GST_PLUGIN_SCANNER:-/opt/homebrew/opt/gstreamer/libexec/gstreamer-1.0/gst-plugin-scanner}"
export DYLD_FALLBACK_LIBRARY_PATH="${DYLD_FALLBACK_LIBRARY_PATH:-/opt/homebrew/lib:/opt/homebrew/opt/gstreamer/lib:/opt/homebrew/opt/glib/lib}"

OUT="/tmp/phone2screen-gst-test.jpg"
rm -f "$OUT"

gst-launch-1.0 -q \
  videotestsrc num-buffers=20 \
  ! video/x-raw,width=320,height=240 \
  ! x264enc tune=zerolatency bitrate=500 \
  ! rtph264pay config-interval=1 \
  ! udpsink host=127.0.0.1 port="$PORT" sync=false &
sender_pid=$!

sleep 1

bytes=$(gst-launch-1.0 -q \
  udpsrc port="$PORT" reuse=true buffer-size=524288 \
  ! application/x-rtp,media=video,encoding-name=H264,payload=96,clock-rate=90000 \
  ! rtpjitterbuffer latency=100 drop-on-latency=true \
  ! rtph264depay ! h264parse config-interval=-1 \
  ! vtdec ! videoconvert ! jpegenc quality=85 \
  ! fdsink fd=1 sync=false async=false > "$OUT" 2>/tmp/phone2screen-gst-test.err || true)

wait "$sender_pid" 2>/dev/null || true

if [[ -f "$OUT" ]]; then
  bytes=$(wc -c < "$OUT" | tr -d ' ')
fi

echo "JPEG bytes: ${bytes:-0}"
head -5 /tmp/phone2screen-gst-test.err 2>/dev/null || true
file "$OUT" 2>/dev/null || true