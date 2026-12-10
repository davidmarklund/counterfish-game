#!/bin/sh
# Exporterar webbversionen till release/web och rättar index.js.
#
# Godot ber om "explicitSwapControl" för WebGL-kontexten. Då ritar
# Emscripten till en dold buffert och kopierar den till canvasen varje
# bild (blitOffscreenFramebuffer), med ett tjugotal synkrona
# gl.getParameter-anrop som väntar in grafikprocessen i Chrome. Det tog
# ungefär halva tiden per bild. Utan flaggan ritar spelet direkt på
# canvasen och webbläsaren visar bilden efter varje requestAnimationFrame.
#
# Användning: GODOT=/sökväg/till/Godot_console.exe ./export_web.sh [målmapp]
set -e
cd "$(dirname "$0")"
GODOT="${GODOT:-$HOME/Downloads/Godot_v4.7.2-stable_win64_console.exe}"
OUT="${1:-release/web}"
mkdir -p "$OUT"
"$GODOT" --headless --export-release "Web" "$OUT/index.html"

FROM='if(contextAttributes.explicitSwapControl\&\&!contextAttributes.renderViaOffscreenBackBuffer){contextAttributes.renderViaOffscreenBackBuffer=true}var contextHandle'
TO='contextAttributes.explicitSwapControl=false;contextAttributes.renderViaOffscreenBackBuffer=false;var contextHandle'
sed -i "s/$FROM/$TO/" "$OUT/index.js"
if ! grep -q 'contextAttributes.explicitSwapControl=false' "$OUT/index.js"; then
	echo "FEL: hittade inte stället att rätta i index.js (ny Godot-version?)" >&2
	exit 1
fi
echo "Klart: $OUT"
