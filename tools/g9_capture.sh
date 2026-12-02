#!/usr/bin/env bash
# Capturi și probe de cadru pentru pasul G9 (rulat din rădăcina repo-ului, în Git Bash).
#   tools/g9_capture.sh <folder> shots   → pregătire, luptă și Târg, EN, 1366×768 și 1920×1080, RTX Medium
#   tools/g9_capture.sh <folder> perf    → proba de cadru 1920×1080, RTX și Intel UHD × Low/Medium/High
# Medium și High pornesc Forward+ prin game/override.cfg (ca în G1/G3/G8); fișierul se șterge după fiecare rulare.
set -u
OUT="$1"; MODE="$2"
G="${GODOT:-godot}"
mkdir -p "$OUT"
WIN_OUT="$(cygpath -m "$(cd "$OUT" && pwd)")"

override() {   # $1 = nivel de calitate
	if [ "$1" -ge 1 ]; then
		printf '[rendering]\nrenderer/rendering_method="forward_plus"\nrenderer/rendering_method.mobile="forward_plus"\n' > game/override.cfg
	else
		rm -f game/override.cfg
	fi
}

window_args() {   # $1 = 1920x1080 | 1366x768
	if [ "$1" = "1920x1080" ]; then echo "--fullscreen"; else echo "--resolution $1"; fi
}

perf() {   # gpu-index, nume gpu, calitate, rezoluție
	local names=(low medium high)
	local tag="$2-${names[$3]}-$4"
	override "$3"
	timeout 300 "$G" --path game $(window_args "$4") --gpu-index "$1" -- --scenario=perf --quality="$3" --lang=en \
		--tag="$tag" --shots="$WIN_OUT" > "$OUT/$tag.log" 2>&1
	rm -f game/override.cfg
	grep -o '"combat":{[^}]*}' "$OUT/$tag.log" | head -c 300; echo "  ← $tag"
}

market() {   # rezoluție
	override 1
	timeout 300 "$G" --path game --resolution "$1" --gpu-index 0 -- --scenario=market --set=v1 --quality=1 --lang=en \
		--tag="targ-rtx-medium-$1" --shots="$WIN_OUT" > "$OUT/targ-$1.log" 2>&1
	rm -f game/override.cfg
	grep "MARKET" "$OUT/targ-$1.log"
}

if [ "$MODE" = "shots" ]; then
	for res in 1366x768 1920x1080; do
		perf 0 rtx 1 "$res"
		market "$res"
	done
elif [ "$MODE" = "perf" ]; then
	for gpu in "0 rtx" "1 uhd"; do
		for q in 0 1 2; do
			perf ${gpu} "$q" 1920x1080
		done
	done
	perf 1 uhd 0 1366x768
fi
