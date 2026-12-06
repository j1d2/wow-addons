#!/usr/bin/env bash
#
# Labels a README/store screenshot: cyan outlines and leader lines on the picture, and short
# titles in a dark strip to its right, cropped to the widest label. Names are blacked out with
# solid boxes (never a blur). Needs ImageMagick 7 (`magick`) and the Liberation Sans font.
#
# Usage: scripts/annotate_screenshot.sh <screenshot.png> <spec> <out.png>
#
# Spec lines, `|` separated, coordinates in the screenshot's pixels:
#   redact|x1,y1 x2,y2                     a solid black box over a character name
#   box|x1,y1 x2,y2                        a cyan outline around a feature
#   label|x,y x,y ... E,y|title|sub line    a leader line to the strip ("E" = the strip's edge);
#                                          the title is centred on the last point's y
# Blank lines and lines starting with # are skipped.

set -euo pipefail

readonly FONT=/usr/share/fonts/liberation/LiberationSans-Bold.ttf
readonly ACCENT='#33e6ff'
readonly SUB_COLOR='#f0f0f0'
readonly STRIP_BG='#15110c'
readonly STRIP_ROOM=400 # strip width before it is cropped to the widest label
readonly STRIP_MARGIN=14

#######################################
# Prints an error and exits.
# Arguments:
#   The message.
#######################################
die() {
  echo "annotate_screenshot: $1" >&2
  exit 1
}

main() {
  [[ $# -eq 3 ]] || die "usage: annotate_screenshot.sh <screenshot.png> <spec> <out.png>"
  local src=$1 spec=$2 out=$3
  command -v magick >/dev/null || die "ImageMagick 7 (magick) is not installed"
  [[ -f $FONT ]] || die "font not found: $FONT"
  [[ -f $src ]] || die "no screenshot: $src"
  [[ -f $spec ]] || die "no spec: $spec"

  local width height
  width=$(magick identify -format %w "$src")
  height=$(magick identify -format %h "$src")
  local label_x=$((width + 23))
  local edge=$((label_x - 4))

  local redacts=() boxes=() lines=() text=()
  local kind a b c points y top
  while IFS='|' read -r kind a b c; do
    case $kind in
      '' | '#'*) ;;
      redact) redacts+=(-draw "rectangle $a") ;;
      box) boxes+=(-draw "roundrectangle $a 4,4") ;;
      label)
        points=${a//E/$edge}
        lines+=(-draw "polyline $points")
        # With northwest gravity -annotate's y is the top of the text: lift it about half a
        # line so the title's capitals are centred on the leader line.
        y=${points##*,}
        top=$((y - 10))
        text+=(-fill "$ACCENT" -pointsize 15 -annotate "+$label_x+$top" "$b")
        if [[ -n $c ]]; then
          text+=(-fill "$SUB_COLOR" -pointsize 13 -annotate "+$label_x+$((top + 18))" "$c")
        fi
        ;;
      *) die "unknown spec line: $kind" ;;
    esac
  done <"$spec"

  local wide
  wide=$(mktemp --suffix=.png -p "$(dirname -- "$out")")
  # shellcheck disable=SC2064 # expand now: the path is fixed
  trap "rm -f -- '$wide'" EXIT
  local draw=()
  if ((${#redacts[@]})); then
    draw+=(-fill black -stroke none "${redacts[@]}")
  fi
  if ((${#boxes[@]})); then
    draw+=(-fill none -stroke "$ACCENT" -strokewidth 3 "${boxes[@]}")
  fi
  if ((${#lines[@]})); then
    draw+=(-fill none -stroke "$ACCENT" -strokewidth 2.5 "${lines[@]}")
  fi
  if ((${#text[@]})); then
    draw+=(-stroke none -font "$FONT" "${text[@]}")
  fi
  magick "$src" -background "$STRIP_BG" -gravity west -extent "$((width + STRIP_ROOM))x$height" \
    -gravity northwest "${draw[@]}" "$wide"

  if ((${#text[@]} == 0)); then
    magick "$wide" -crop "${width}x$height+0+0" +repage -strip "$out"
    return
  fi
  # Crop the strip to its widest label plus a margin.
  local text_width text_x
  read -r text_width text_x < <(magick "$wide" -crop "${STRIP_ROOM}x$height+$label_x+0" +repage \
    -fuzz 3% -trim -format '%w %X\n' info: | tr -d '+')
  magick "$wide" -crop "$((label_x + text_x + text_width + STRIP_MARGIN))x$height+0+0" +repage -strip "$out"
}

main "$@"
