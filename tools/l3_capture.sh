#!/usr/bin/env bash
# Capturile pasului L3 (rulat din rădăcina repo-ului, în Git Bash): tools/l3_capture.sh <folder>
# Pregătire (shop-preview, traits), luptă (vfx, liveshop), Târg (market), Pact (pacts); EN și RO; 1366×768 și 1920×1080.
set -u
OUT="$1"
G="${GODOT:-godot}"
mkdir -p "$OUT"
WIN_OUT="$(cygpath -m "$(cd "$OUT" && pwd)")"
fail=0
for sc in shop-preview traits vfx liveshop market pacts; do
	for lang in en ro; do
		for res in 1366x768 1920x1080; do
			w="${res%x*}"
			timeout 300 "$G" --path game --windowed --resolution "$res" -- --scenario="$sc" --arena=0 --lang="$lang" \
				--prefix="$sc" --tag="$lang-$w" --shots="$WIN_OUT" > "$OUT/$sc-$lang-$w.log" 2>&1 || { echo "FAIL $sc $lang $res"; fail=1; }
		done
	done
done
exit $fail
