#!/usr/bin/env bash
# Capturile pasului L4 (rulat din rădăcina repo-ului, în Git Bash): tools/l4_capture.sh <folder>
# Cea mai aglomerată luptă 9v9 (scenariul `perf`, G8) la 1× și 4×, text complet (înainte) și redus (după), EN și RO,
# 1366×768 și 1920×1080. Numele: pfp-03b-<mod>-<limbă>-<lățime>-<viteză>x-lupta.jpg
set -u
OUT="$1"
G="${GODOT:-godot}"
mkdir -p "$OUT"
WIN_OUT="$(cygpath -m "$(cd "$OUT" && pwd)")"
for mode in full reduced; do
	for lang in en ro; do
		for res in 1366x768 1920x1080; do
			w="${res%x*}"
			for sp in 1 4; do
				timeout 400 "$G" --path game --windowed --resolution "$res" -- --scenario=perf --arena=0 --lang="$lang" \
					--combat-text="$mode" --speed="$sp" --shot-at=9000 --tag="$mode-$lang-$w-${sp}x" --shots="$WIN_OUT" \
					> "$OUT/perf-$mode-$lang-$w-${sp}x.log" 2>&1 || echo "FAIL $mode $lang $res $sp"
			done
		done
	done
done
