#!/bin/sh
# One-time first-boot ALSA initialization for RK809 codec on TYC4A:
# sets default Playback Path to SPK so built-in speakers work out of the box
# without overriding subsequent user or alsactl changes.

STAMP="/var/lib/tyc4a/.audio-init-done"
[ -f "$STAMP" ] && exit 0

CARD=""
if [ -r /proc/asound/cards ]; then
	CARD=$(awk '/rk809|rk817/ { gsub(/^[[:space:]]+|[[:space:]]+$/, "", $1); print $1; exit }' /proc/asound/cards 2>/dev/null)
fi
[ -n "$CARD" ] || exit 0

if amixer -c "$CARD" sget "Playback Path" >/dev/null 2>&1; then
	amixer -c "$CARD" -q sset "Playback Path" "SPK" 2>/dev/null || true
	# Keep DAC within rk817 codec valid range [0, 252] if supported
	if amixer -c "$CARD" sget "DAC" >/dev/null 2>&1; then
		amixer -c "$CARD" -q sset "DAC" 242 2>/dev/null || true
	fi
	alsactl store "$CARD" 2>/dev/null || alsactl store 2>/dev/null || true
fi

mkdir -p /var/lib/tyc4a
touch "$STAMP"
exit 0
