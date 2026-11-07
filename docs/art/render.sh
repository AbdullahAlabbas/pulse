#!/bin/bash
# Renders the images in docs/images from art.html with headless Chrome, at 2× (3× for the case study).
# README images are saved as JPEG to keep the repo small; social and case-study images stay full-quality PNG in
# docs/images/social, which git ignores.
# First refresh the app renders they use:
#   for m in dark light; do for t in mac claude; do build/Pulse.app/Contents/MacOS/Pulse --render-panel docs/images/raw/panel-$t-$m.png $m $t --demo; done
#   build/Pulse.app/Contents/MacOS/Pulse --render-menubar docs/images/raw/menubar-$m.png $m --demo; done
# The week sequence (drain-0…5-dark.png) uses `--render-menubar … dark --values week,session,cpu,gpu,memory`.
set -euo pipefail
cd "$(dirname "$0")"
CHROME="/Applications/Google Chrome.app/Contents/MacOS/Google Chrome"
OUT=../images

mkdir -p "$OUT/social"

render() { # view width height scale output.png
  "$CHROME" --headless=new --disable-gpu --hide-scrollbars --allow-file-access-from-files \
    --force-device-scale-factor="$4" --window-size="$2,$3" --virtual-time-budget=4000 \
    --screenshot="$5" "file://$PWD/art.html?view=$1" 2>/dev/null
}

readme() { # view width height
  render "$1" "$2" "$3" 2 "$OUT/$1.png"
  sips -s format jpeg -s formatOptions 88 "$OUT/$1.png" --out "$OUT/$1.jpg" >/dev/null && rm "$OUT/$1.png"
  echo "$OUT/$1.jpg"
}

social() { # view width height scale
  render "$1" "$2" "$3" "$4" "$OUT/social/$1.png"
  echo "$OUT/social/$1.png"
}

readme hero 1280 640
readme menubar 1200 560
readme tabs 1200 790
social linkedin-4x5 1080 1350 2
social linkedin-1x1 1080 1080 2
social case-cover 1280 720 3
social case-week 1280 720 3
social case-evolution 1280 720 3

# Versions without the headline, for pages that already title each image (the portfolio case study).
bare() { # view width height
  "$CHROME" --headless=new --disable-gpu --hide-scrollbars --allow-file-access-from-files \
    --force-device-scale-factor=2 --window-size="$2,$3" --virtual-time-budget=4000 \
    --screenshot="$OUT/social/$1-bare.png" "file://$PWD/art.html?view=$1&bare" 2>/dev/null
  echo "$OUT/social/$1-bare.png"
}
bare menubar 1200 380
bare case-week 1280 400
bare case-evolution 1280 360
