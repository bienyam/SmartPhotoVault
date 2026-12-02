#!/bin/bash
# Seeds the simulator's Photos library for the seniors walkthrough (promo/seniors-video/board.md, section 5).
# Only the photos pinned in seniors-photos.tsv are used: CC0 / public domain, objects only, each one checked by eye
# for people, hands, faces, names and logos before it was pinned, and each one credited in credits.csv.
#
# The library:
#   - 15 photos older than 2 years for the archive: 5 garden flowers, 4 birthday cakes (one is the hero for
#     Get back), 6 mountains, dated 760 to 1100 days back;
#   - an ordinary recent library (flowers, dogs), 2 exact duplicate pairs, a dog and a cake look-alike set,
#     and blurry, dark and accidental frames, so every Free up shelf has rows;
#   - exactly 3 videos of about 60, 80 and 105 MB (slow pans), so Large videos lists those 3;
#   - phone-sized files (about 3-4 MB, grain.py), renamed IMG_4xxx.JPG / .MOV in date order. No receipts,
#     no screenshots, no "-copy" names.
#
#   seed-seniors.sh <simulator-udid> <work-dir>
set -uo pipefail
UDID="$1"
OUT="$2"
HERE="$(cd "$(dirname "$0")" && pwd)"
mkdir -p "$OUT/raw" "$OUT/lib" "$OUT/clips"
echo "file,title,creator,license,source" > "$OUT/credits.csv"

ago() { date -u -v-"$1"d -v"$2"H -v"$3"M +"%Y:%m:%d %H:%M:00"; }
setdate() { exiftool -q -overwrite_original "-AllDates=$2" "$1" || true; }
fullsize() { python3 "$HERE/grain.py" "$1" >> "$OUT/sizes.txt" 2>&1 || true; }

old_n=0; recent_n=0; got=0
while IFS=$'\t' read -r role name url title creator license src; do
  [ "$role" = "role" ] && continue
  f="$OUT/raw/$name.bin"
  curl -fsSL -A "tidyaway-promo-capture" --retry 3 --max-time 60 "$url" -o "$f" || { echo "MISSING $name $url"; continue; }
  dest="$OUT/lib/$role-$name.jpg"
  magick "$f[0]" -auto-orient -resize '4032x4032' -unsharp 0x1 -quality 93 "$dest" 2>/dev/null || { echo "BAD $name"; continue; }
  printf '%s,"%s","%s",%s,%s\n' "$name" "${title//\"/}" "${creator//\"/}" "$license" "$src" >> "$OUT/credits.csv"
  got=$((got + 1))
  case "$role" in
    old|hero)
      # Spread across 760-1100 days, morning to evening, in a fixed order.
      setdate "$dest" "$(ago $(( 770 + old_n * 21 )) $(( 9 + old_n % 9 )) $(( (old_n * 7) % 59 )))"
      old_n=$((old_n + 1)) ;;
    video) : ;;  # stills for the clips only; not added to Photos
    *)
      setdate "$dest" "$(ago $(( 6 + recent_n * 17 )) $(( 10 + recent_n % 8 )) $(( (recent_n * 11) % 59 )))"
      recent_n=$((recent_n + 1)) ;;
  esac
done < "$HERE/seniors-photos.tsv"
echo "downloaded $got pinned photos (old $old_n, recent $recent_n)"
[ "$(ls "$OUT"/lib/hero-*.jpg 2>/dev/null | wc -l)" -eq 1 ] || { echo "No hero cake"; exit 1; }
[ "$(ls "$OUT"/lib/old-*.jpg "$OUT"/lib/hero-*.jpg 2>/dev/null | wc -l)" -eq 15 ] || { echo "Need exactly 15 old photos"; exit 1; }

# Look-alike sets: the dog (3 frames) and the cake (2 frames), a second apart.
n=0
for spec in "alike-dog12:3:9" "alike-cake18:2:4"; do
  base="$OUT/lib/${spec%%:*}.jpg"; rest="${spec#*:}"; frames="${rest%%:*}"; days="${rest#*:}"
  [ -f "$base" ] || continue
  stamp=$(ago "$days" 15 $(( 10 + n )))
  setdate "$base" "${stamp%:*}:00"
  for k in $(seq 1 $(( frames - 1 ))); do
    out="$OUT/lib/alikeframe$n-$k.jpg"
    magick "$base" -gravity center -crop "$(( 100 - k ))%x$(( 100 - k ))%+$(( k * 3 ))+0" +repage \
      -modulate "$(( 98 + k )),100,100" -quality 92 "$out"
    setdate "$out" "${stamp%:*}:0$k"
  done
  n=$((n + 1))
done

# Blurry: out-of-focus copies of 8 recent photos.
i=0
for f in "$OUT"/lib/recent-flower*.jpg "$OUT"/lib/recent-dog4.jpg; do
  [ "$i" -ge 8 ] && break
  out="$OUT/lib/blurry-$i.jpg"
  magick "$f" -blur 0x90 -quality 92 "$out"
  setdate "$out" "$(ago $(( 4 + i * 11 )) 13 $i)"
  i=$((i + 1))
done

# Too dark to see, and accidental pocket frames.
for i in $(seq 0 7); do
  out="$OUT/lib/dark-$i.jpg"
  magick -size 3024x4032 xc:"#050404" -attenuate 0.15 +noise Gaussian -blur 0x2 -quality 88 "$out"
  setdate "$out" "$(ago $(( 3 + i * 9 )) 22 $i)"
  out="$OUT/lib/pocket-$i.jpg"
  magick -size 756x1008 plasma:"#3a2a1e"-"#0c0907" -resize 3024x4032 -blur 0x24 -attenuate 0.25 +noise Gaussian \
    -modulate 70 -quality 88 "$out"
  setdate "$out" "$(ago $(( 6 + i * 7 )) 17 $i)"
done

# Phone-sized files for everything (the duplicate copies are made after, so they stay byte-identical).
for f in "$OUT"/lib/*.jpg; do fullsize "$f"; done

# Exact duplicate pairs: two recent photos saved twice (renamed below, so no "-copy" name appears).
for f in "$OUT"/lib/dup-*.jpg; do cp "$f" "${f%.jpg}-again.jpg"; done

# Exactly 3 videos: slow pans, about 60, 80 and 105 MB (12 Mbit/s).
mk_clip() { # <photo> <seconds> <out> <days-ago>
  ffmpeg -loglevel error -y -loop 1 -i "$1" -t "$2" \
    -vf "scale=1080:1920:force_original_aspect_ratio=increase,crop=1080:1920,zoompan=z='min(zoom+0.0008,1.15)':d=1:s=1080x1920:fps=30,format=yuv420p" \
    -c:v libx264 -preset ultrafast -b:v 12M -maxrate 12M -bufsize 24M \
    -metadata creation_time="$(date -u -v-"$4"d +%Y-%m-%dT%H:%M:%SZ)" "$3"
}
v=0
for spec in "40:58" "55:121" "70:203"; do
  src=$(ls "$OUT"/lib/video-*.jpg | sed -n "$(( v + 1 ))p")
  [ -n "$src" ] || continue
  mk_clip "$src" "${spec%%:*}" "$OUT/clips/clip-$v.mov" "${spec#*:}"
  v=$((v + 1))
done
rm -f "$OUT"/lib/video-*.jpg
ls -l "$OUT"/clips | awk 'NR>1 {print "video bytes:", $5, $9}'

# Camera-style names in date order (as an iPhone numbers them). The hero cake's name goes to hero.txt.
echo "camera_name,seed_name" > "$OUT/names.csv"
{
  for f in "$OUT"/lib/*.jpg; do
    printf '%s\t%s\n' "$(exiftool -s3 -d '%Y%m%d%H%M%S' -DateTimeOriginal "$f" 2>/dev/null || echo 0)" "$f"
  done
  for f in "$OUT"/clips/*.mov; do
    printf '%s\t%s\n' "$(exiftool -s3 -d '%Y%m%d%H%M%S' -CreateDate "$f" 2>/dev/null || echo 0)" "$f"
  done
} | sort | {
  num=4127
  while IFS=$'\t' read -r _ f; do
    [ -f "$f" ] || continue
    ext=JPG; case "$f" in *.mov) ext=MOV ;; esac
    new="$(dirname "$f")/IMG_$num.$ext"
    mv "$f" "$new"
    echo "IMG_$num.$ext,$(basename "$f")" >> "$OUT/names.csv"
    case "$f" in */hero-*) echo "IMG_$num.$ext" > "$OUT/hero.txt" ;; esac
    num=$(( num + 1 + RANDOM % 3 ))
  done
}
echo "hero: $(cat "$OUT/hero.txt" 2>/dev/null)"
ls -l "$OUT"/lib | awk '$5>0 && $5<2000000 {n++} END {print "photos under 2 MB:", n+0}'

shopt -s nullglob
media=("$OUT"/lib/*.JPG "$OUT"/clips/*.MOV)
echo "Adding ${#media[@]} files: $(ls "$OUT"/lib/*.JPG | wc -l) photos, $(ls "$OUT"/clips/*.MOV | wc -l) videos"
[ "$(ls "$OUT"/clips/*.MOV | wc -l)" -eq 3 ] || { echo "Need exactly 3 videos"; exit 1; }
xcrun simctl addmedia "$UDID" "${media[@]}"
