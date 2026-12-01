#!/bin/bash
# Fills a simulator's Photos library for the Round 2 promo screen recordings.
# Photos: public-domain / CC0 only (Openverse), each one credited in credits.csv.
# Generated: dark, blurry, pocket ("accidental") frames, look-alike sets, short clips.
# No people are searched for; nothing personal is used.
#
#   seed-library.sh <simulator-udid> <work-dir>
set -uo pipefail
UDID="$1"
OUT="$2"
mkdir -p "$OUT/raw" "$OUT/lib" "$OUT/clips"
echo "file,title,creator,license,source" > "$OUT/credits.csv"

# EXIF date N days ago at a given hour (Photos sorts and groups by it).
ago() { date -u -v-"$1"d -v"$2"H -v"$3"M +"%Y:%m:%d %H:%M:00"; }

# fetch <query> <count> <prefix> <min-days-ago> <max-days-ago>
fetch() {
  local q="$1" n="$2" p="$3" lo="$4" hi="$5" i=0 page=1
  while [ "$i" -lt "$n" ] && [ "$page" -le 3 ]; do
    local enc; enc=$(python3 -c 'import urllib.parse,sys;print(urllib.parse.quote(sys.argv[1]))' "$q")
    curl -fsS -A "tidyaway-promo-capture" --max-time 30 \
      "https://api.openverse.org/v1/images/?q=${enc}&license=cc0,pdm&page_size=20&page=${page}&mature=false&source=stocksnap,wordpress" \
      -o "$OUT/raw/$p-$page.json" || break
    while IFS=$'\t' read -r url title creator license src; do
      [ "$i" -ge "$n" ] && break
      local f="$OUT/raw/$p-$i.bin"
      curl -fsSL -A "tidyaway-promo-capture" --max-time 40 "$url" -o "$f" || continue
      local dest="$OUT/lib/$p-$i.jpg"
      magick "$f[0]" -auto-orient -resize '4032x4032' -unsharp 0x1 -quality 93 "$dest" 2>/dev/null || continue
      local w; w=$(magick identify -format '%w' "$dest" 2>/dev/null || echo 0)
      [ "${w:-0}" -lt 900 ] && { rm -f "$dest"; continue; }
      local days=$(( lo + RANDOM % (hi - lo + 1) ))
      exiftool -q -overwrite_original "-AllDates=$(ago "$days" $(( 9 + RANDOM % 10 )) $(( RANDOM % 59 )))" "$dest" || true
      printf '%s,"%s","%s",%s,%s\n' "$(basename "$dest")" "${title//\"/}" "${creator//\"/}" "$license" "$src" >> "$OUT/credits.csv"
      i=$((i + 1))
    done < <(python3 - "$OUT/raw/$p-$page.json" <<'PY'
import json, sys
for r in json.load(open(sys.argv[1])).get("results", []):
    url = r.get("url") or ""
    if not url.lower().split("?")[0].endswith((".jpg", ".jpeg", ".png")):
        continue
    print("\t".join([url, (r.get("title") or "")[:80], (r.get("creator") or "")[:60],
                     (r.get("license") or "") + " " + (r.get("license_version") or ""),
                     r.get("foreign_landing_url") or url]).replace("\n", " "))
PY
)
    page=$((page + 1))
    sleep 3
  done
  echo "$p: $i photos"
}

# The "reminder" shots TidyAway groups (parking, whiteboards) are months old.
fetch "parking lot"        10 parking    30 250
fetch "parking garage"      6 garage     30 250
fetch "whiteboard"          8 board      40 200
fetch "wood table"          3 table      20 200
# An ordinary library around them.
fetch "food plate"         14 food        5 500
fetch "beach"              10 beach      10 600
fetch "dog"                 8 dog         3 400
# Older than 2 years, so "Over 2 years old" in Archive > Filter has something to move (P2).
fetch "mountain landscape"  8 mountain  760 1100
fetch "flowers garden"      8 flower      5 500
fetch "city street"         8 street      5 500
fetch "birthday cake"       6 cake       30 400

# Look-alike sets: 5 near-identical frames a second apart from 4 photos.
n=0
for base in "$OUT"/lib/dog-0.jpg "$OUT"/lib/food-1.jpg "$OUT"/lib/beach-2.jpg "$OUT"/lib/cake-0.jpg; do
  [ -f "$base" ] || continue
  stamp=$(ago $(( 2 + n * 9 )) 15 $(( 10 + n )))
  for k in 1 2 3 4; do
    out="$OUT/lib/alike$n-$k.jpg"
    magick "$base" -gravity center -crop "$(( 100 - k ))%x$(( 100 - k ))%+$(( k * 3 ))+0" +repage \
      -modulate "$(( 98 + k )),100,100" -quality 88 "$out"
    exiftool -q -overwrite_original "-AllDates=${stamp%:*}:0$k" "$out" || true
  done
  exiftool -q -overwrite_original "-AllDates=${stamp%:*}:00" "$base" || true
  n=$((n + 1))
done

# Blurry: out-of-focus copies of 8 ordinary photos.
i=0
for f in "$OUT"/lib/street-*.jpg "$OUT"/lib/flower-*.jpg; do
  [ "$i" -ge 8 ] && break
  out="$OUT/lib/blurry-$i.jpg"
  magick "$f" -blur 0x90 -quality 92 "$out"
  exiftool -q -overwrite_original "-AllDates=$(ago $(( 4 + i * 11 )) 13 $i)" "$out" || true
  i=$((i + 1))
done

# Too dark to see: nearly black frames.
for i in $(seq 0 7); do
  out="$OUT/lib/dark-$i.jpg"
  magick -size 3024x4032 xc:"#050404" -attenuate 0.15 +noise Gaussian -blur 0x2 -quality 88 "$out"
  exiftool -q -overwrite_original "-AllDates=$(ago $(( 3 + i * 9 )) 22 $i)" "$out" || true
done

# Accidental: dim, soft fabric-and-floor frames with nothing in them.
for i in $(seq 0 7); do
  out="$OUT/lib/pocket-$i.jpg"
  magick -size 756x1008 plasma:"#3a2a1e"-"#0c0907" -resize 3024x4032 -blur 0x24 -attenuate 0.25 +noise Gaussian \
    -modulate 70 -quality 88 "$out"
  exiftool -q -overwrite_original "-AllDates=$(ago $(( 6 + i * 7 )) 17 $i)" "$out" || true
done

# Exact duplicates: two photos saved twice.
for f in beach-0 mountain-0; do
  [ -f "$OUT/lib/$f.jpg" ] && cp "$OUT/lib/$f.jpg" "$OUT/lib/$f-copy.jpg"
done

# Receipts: fictional shops, printed on paper, photographed at an angle on a table. 3 to 10 months old.
FONT="/System/Library/Fonts/Supplemental/Courier New.ttf"
[ -f "$FONT" ] || FONT="Courier"
SHOPS=("CORNER MARKET" "BLUE FERN CAFE" "MAPLE HARDWARE" "SUNNY PHARMACY" "CITY PARKING" "GREEN LEAF GROCER" "OAK STREET DINER" "BRIGHT AUTO SERVICE" "RIVERSIDE BOOKS" "HILLTOP GAS" "PIXEL PRINT SHOP" "LAKESIDE DELI")
ITEMS=("MILK 1GAL" "BREAD" "COFFEE" "BANANAS" "EGGS DOZ" "PAPER TOWELS" "SCREWS 50PK" "TAPE" "BATTERIES AA" "SANDWICH" "SALAD" "PARKING 2HR" "OIL CHANGE" "NOTEBOOK" "PRINTS 4X6" "SODA" "CHIPS" "APPLES")
for i in $(seq 0 11); do
  shop="${SHOPS[$i]}"; lines=""; total=0
  for k in $(seq 1 $(( 3 + RANDOM % 5 ))); do
    item="${ITEMS[$(( RANDOM % ${#ITEMS[@]} ))]}"; cents=$(( 199 + RANDOM % 2400 )); total=$(( total + cents ))
    lines="$lines$(printf '%-18s %6d.%02d' "$item" $(( cents / 100 )) $(( cents % 100 )))
"
  done
  tax=$(( total * 7 / 100 )); total=$(( total + tax ))
  text="      $shop
   $(( 100 + RANDOM % 899 )) MAIN ST
  $(date -u -v-$(( 90 + i * 20 ))d +%m/%d/%Y)  $(( 8 + RANDOM % 11 )):$(( 10 + RANDOM % 49 ))
--------------------------
${lines}--------------------------
$(printf '%-18s %6d.%02d' TAX $(( tax / 100 )) $(( tax % 100 )))
$(printf '%-18s %6d.%02d' TOTAL $(( total / 100 )) $(( total % 100 )))

  VISA ****$(( 1000 + RANDOM % 8999 ))
   THANK YOU!"
  magick -size 620x -background "#fbfaf6" -fill "#2b2b2b" -font "$FONT" -pointsize 26 -interline-spacing 6     "label:$text" -bordercolor "#fbfaf6" -border 30x40 -attenuate 0.4 +noise Gaussian "$OUT/raw/rcpt-$i.png"
  table="$OUT/lib/table-$(( i % 3 )).jpg"; [ -f "$table" ] || table="xc:#7a5a3c"
  out="$OUT/lib/receipt-$i.jpg"
  magick \( "$table" -resize 3024x4032^ -gravity center -extent 3024x4032 \)     \( "$OUT/raw/rcpt-$i.png" -resize 1700x -background none -rotate "$(( RANDOM % 17 - 8 ))"        \( +clone -background black -shadow 60x25+20+30 \) +swap -background none -layers merge +repage \)     -gravity center -geometry "$(printf '%+d%+d' $(( RANDOM % 200 - 100 )) $(( RANDOM % 200 - 100 )))" -composite     -modulate "$(( 88 + RANDOM % 14 )),95,100" -blur 0x1.2 -quality 88 "$out" || continue
  exiftool -q -overwrite_original "-AllDates=$(ago $(( 90 + i * 20 )) $(( 9 + RANDOM % 10 )) $i)" "$out" || true
done
rm -f "$OUT"/lib/table-*.jpg

# Short clips (slow pans over library photos) so the library has ordinary videos too.
mk_clip() { # <photo> <seconds> <out> <days-ago>
  ffmpeg -loglevel error -y -loop 1 -i "$1" -t "$2" \
    -vf "scale=1080:1920:force_original_aspect_ratio=increase,crop=1080:1920,zoompan=z='min(zoom+0.0008,1.15)':d=1:s=1080x1920:fps=30,format=yuv420p" \
    -c:v libx264 -preset ultrafast -b:v 12M -metadata creation_time="$(date -u -v-"$4"d +%Y-%m-%dT%H:%M:%SZ)" "$3"
}
mk_clip "$OUT/lib/beach-1.jpg"    20 "$OUT/clips/clip-beach.mov"  12
mk_clip "$OUT/lib/dog-1.jpg"      15 "$OUT/clips/clip-dog.mov"     4
if [ "${SEED_SCENES:-all}" != "p2" ]; then
# A 12-minute recording (lands in Long videos and Large videos).
mk_clip "$OUT/lib/mountain-1.jpg" 720 "$OUT/clips/clip-concert.mov" 40
# A few more ordinary home videos of a few minutes each, so Large videos has a real list (P1).
mk_clip "$OUT/lib/street-1.jpg"   240 "$OUT/clips/clip-street.mov"  60
mk_clip "$OUT/lib/flower-1.jpg"   150 "$OUT/clips/clip-garden.mov"  95
mk_clip "$OUT/lib/cake-1.jpg"      90 "$OUT/clips/clip-cake.mov"   130
fi

shopt -s nullglob
media=("$OUT"/lib/*.jpg "$OUT"/clips/*.mov)
echo "Adding ${#media[@]} files: $(ls "$OUT"/lib/*.jpg 2>/dev/null | wc -l) photos, $(ls "$OUT"/clips/*.mov 2>/dev/null | wc -l) videos"
[ "${#media[@]}" -ge 60 ] || { echo "Too few files to make a believable library"; exit 1; }
xcrun simctl addmedia "$UDID" "${media[@]}"
