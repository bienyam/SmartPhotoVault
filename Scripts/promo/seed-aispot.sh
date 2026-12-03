#!/bin/bash
# Seeds the simulator's Photos library for the AI spot (promo/ai-spot/capture-spec.md, rev B, 2026-12-03).
# Scenes filmed from it: AS-1 (Worth a look), AS-2 (Receipts & documents), AS-3 (Large videos), AS-7 (check-in).
# Every number on screen stays real app output; nothing is painted on.
#
#   memory videos          3 family videos made from the AI spot's own stills (Scripts/promo/aispot/memory-*.png):
#                          toast (about 102 MB), graduation (about 79 MB), anniversary (about 59 MB), 45 s, 1920x1080,
#                          a slow zoom and fine grain, CBR 18 / 14 / 10.5 Mbit/s, silent AAC. Dated in story order:
#                          anniversary oldest, toast newest, all over 30 days old. Faces allowed here (Ben, rev B).
#   receipts & documents   the CC0 / public-domain photos in Scripts/promo/aispot/receipts (sources in
#                          aispot-media.tsv), up to two crops per source, 120-700 days old. The deciding recognition
#                          check runs in the simulator (testAS0PaperCheck); paper-dryrun.swift is information only.
#   accidental shots       8 dim pocket / floor frames (as in the seniors seed)
#   filler                 the seniors seed's pinned CC0 flowers, cakes, mountains and dogs (seniors-photos.tsv),
#                          plus 3 small filler videos, all under 60 MB
#   not seeded             screenshots; anything else with people or logos
# All photos are phone-sized (grain.py) and every file is renamed IMG_4xxx in date order.
#
#   seed-aispot.sh <simulator-udid> <work-dir>
set -uo pipefail
UDID="$1"
OUT="$2"
HERE="$(cd "$(dirname "$0")" && pwd)"
mkdir -p "$OUT/raw" "$OUT/lib" "$OUT/clips"
echo "file,title,creator,license,source" > "$OUT/credits.csv"
: > "$OUT/sizes.txt"

ago() { date -u -v-"$1"d -v"$2"H -v"$3"M +"%Y:%m:%d %H:%M:00"; }
setdate() { exiftool -q -overwrite_original "-AllDates=$2" "$1" || true; }

# 1. Filler: the seniors seed's pinned CC0 photos (objects and scenery only, checked by eye when pinned).
n=0; got=0
while IFS=$'\t' read -r role name url title creator license src; do
  case "$role" in old|recent|hero|alike) ;; *) continue ;; esac
  f="$OUT/raw/$name.bin"
  curl -fsSL -A "tidyaway-promo-capture" --retry 3 --max-time 60 "$url" -o "$f" || { echo "MISSING $name $url"; continue; }
  dest="$OUT/lib/filler-$name.jpg"
  magick "$f[0]" -auto-orient -resize '4032x4032' -unsharp 0x1 -quality 93 "$dest" 2>/dev/null || { echo "BAD $name"; continue; }
  printf '%s,"%s","%s",%s,%s\n' "$name" "${title//\"/}" "${creator//\"/}" "$license" "$src" >> "$OUT/credits.csv"
  setdate "$dest" "$(ago $(( 5 + n * 13 )) $(( 9 + n % 9 )) $(( (n * 7) % 59 )))"
  n=$((n + 1)); got=$((got + 1))
done < "$HERE/seniors-photos.tsv"
echo "filler photos: $got" | tee -a "$OUT/sizes.txt"

# 2. Accidental: 8 dim, soft pocket / floor frames.
for i in $(seq 0 7); do
  out="$OUT/lib/pocket-$i.jpg"
  magick -size 756x1008 plasma:"#3a2a1e"-"#0c0907" -resize 3024x4032 -blur 0x24 -attenuate 0.25 +noise Gaussian \
    -modulate 70 -quality 88 "$out"
  setdate "$out" "$(ago $(( 6 + i * 23 )) 17 $i)"
done

# 3. Receipts & documents: the committed CC0 / public-domain photos, dated 120-700 days back. Each source photo comes
#    in up to two crops (r01a / r01b: the same paper, framed wider or tighter); both are seeded, and the in-simulator
#    dry run (testAS0PaperCheck) keeps the one crop per source that the app's own recognition files best, deleting
#    the rest off camera before TidyAway's first look. A source keeps one date for both of its crops.
i=0
for f in "$HERE"/aispot/receipts/*.jpg; do
  base="$(basename "$f" .jpg)"
  src="${base%%-*}"; src="${src%[ab]}"; k=$(( 10#${src#r} - 1 ))
  out="$OUT/lib/paper-$base.jpg"
  magick "$f" -auto-orient -resize '4032x4032' -quality 93 "$out"
  setdate "$out" "$(ago $(( 120 + k * 63 )) $(( 11 + k % 7 )) $(( (k * 13) % 59 )))"
  i=$((i + 1))
done
awk -F'\t' 'NR>1 && $1=="receipt" {printf "%s,\"%s\",\"%s\",%s,%s\n", $2, $4, $5, $6, $7}' "$HERE/aispot-media.tsv" >> "$OUT/credits.csv"

# Phone-sized files for every camera photo (grain moves the app's sharpness and light scores by under 3 and 1.5).
ls "$OUT"/lib/*.jpg | xargs -P 4 -n 8 python3 "$HERE/grain.py" >> "$OUT/sizes.txt" 2>&1 || true

# 3b. The macOS recognition dry run, for information only: in run 1 it passed 3 files of which fewer than 3 were filed
#     as paperwork in the simulator, so the deciding pass is now in the simulator itself (testAS0PaperCheck).
swift "$HERE/paper-dryrun.swift" "$OUT"/lib/paper-*.jpg | tee "$OUT/paper-dryrun.txt"
echo "receipt crops seeded: $i (macOS dry run lands: $(grep -c '^LANDS' "$OUT/paper-dryrun.txt"))" | tee -a "$OUT/sizes.txt"

# 4. Memory videos: Ben's reference encode (promo/ai-spot/v2/seed): the still looped, a slow zoom
#    (zoompan z=1.0+0.0009*on), fine grain (noise alls=6), libx264 veryfast CBR, silent AAC, 45 s at 30 fps.
memory() { # <still> <Mbit/s> <out> <days-ago> <title>
  local rate="$2"
  ffmpeg -loglevel error -y -loop 1 -framerate 30 -i "$1" -f lavfi -i anullsrc=r=44100:cl=stereo -t 45 \
    -vf "scale=1920:1080:force_original_aspect_ratio=increase,crop=1920:1080,zoompan=z='1.0+0.0009*on':d=1:s=1920x1080:fps=30,noise=alls=6:allf=t+u,format=yuv420p" \
    -c:v libx264 -preset veryfast -b:v "${rate}M" -minrate "${rate}M" -maxrate "${rate}M" -bufsize "$(python3 -c "print($rate*2)")M" \
    -x264-params nal-hrd=cbr -c:a aac -b:a 128k -shortest \
    -metadata creation_time="$(date -u -v-"$4"d -v14H -v20M +%Y-%m-%dT%H:%M:%SZ)" -metadata title="$5" "$3"
}
started=$(date +%s)
memory "$HERE/aispot/memory-anniversary.png" 10.5 "$OUT/clips/clip-anniversary.mov" 610 "Anniversary" &
memory "$HERE/aispot/memory-graduation.png" 14 "$OUT/clips/clip-graduation.mov" 290 "Graduation" &
wait
memory "$HERE/aispot/memory-toast.png" 18 "$OUT/clips/clip-toast.mov" 47 "Toast" &
# 4b. Filler videos, all well under 60 MB: slow pans of the seniors seed's video stills (CC0 scenery).
k=0
while IFS=$'\t' read -r role name url title creator license src; do
  [ "$role" = "video" ] || continue
  f="$OUT/raw/v-$name.bin"
  curl -fsSL -A "tidyaway-promo-capture" --retry 3 --max-time 60 "$url" -o "$f" || continue
  printf '%s,"%s","%s",%s,%s\n' "$name" "${title//\"/}" "${creator//\"/}" "$license" "$src" >> "$OUT/credits.csv"
  secs=$(echo "30 22 15" | cut -d' ' -f$(( k + 1 ))); days=$(echo "12 160 420" | cut -d' ' -f$(( k + 1 )))
  ffmpeg -loglevel error -y -loop 1 -framerate 30 -i "$f" -t "$secs" \
    -vf "scale=1080:1920:force_original_aspect_ratio=increase,crop=1080:1920,zoompan=z='min(zoom+0.0004,1.15)':d=1:s=1080x1920:fps=30,noise=alls=8:allf=t+u,format=yuv420p" \
    -c:v libx264 -preset ultrafast -b:v 12M -minrate 12M -maxrate 12M -bufsize 12M \
    -metadata creation_time="$(date -u -v-"$days"d +%Y-%m-%dT%H:%M:%SZ)" "$OUT/clips/clip-filler-$k.mov"
  k=$((k + 1))
done < "$HERE/seniors-photos.tsv"
wait
echo "videos encoded in $(( $(date +%s) - started )) s" | tee -a "$OUT/sizes.txt"
ls -l "$OUT"/clips | awk 'NR>1 {print "video bytes:", $5, $9}' | tee -a "$OUT/sizes.txt"

# 5. Camera-style names in date order (as an iPhone numbers them).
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
    case "$f" in *.mov) ext=MOV ;; *) ext=JPG ;; esac
    new="$(dirname "$f")/IMG_$num.$ext"
    mv "$f" "$new"
    echo "IMG_$num.$ext,$(basename "$f")" >> "$OUT/names.csv"
    case "$f" in
      */clip-toast.mov) echo "IMG_$num.$ext" > "$OUT/toast.txt" ;;
      */clip-graduation.mov) echo "IMG_$num.$ext" > "$OUT/graduation.txt" ;;
      */clip-anniversary.mov) echo "IMG_$num.$ext" > "$OUT/anniversary.txt" ;;
    esac
    num=$(( num + 2 + (num % 3) ))
  done
}
echo "toast: $(cat "$OUT/toast.txt" 2>/dev/null), graduation: $(cat "$OUT/graduation.txt" 2>/dev/null), anniversary: $(cat "$OUT/anniversary.txt" 2>/dev/null)" | tee -a "$OUT/sizes.txt"
grep -E 'paper-|clip-' "$OUT/names.csv" | tee -a "$OUT/sizes.txt"

shopt -s nullglob
media=("$OUT"/lib/*.JPG "$OUT"/clips/*.MOV)
echo "Adding ${#media[@]} files"
for ((s = 0; s < ${#media[@]}; s += 40)); do
  xcrun simctl addmedia "$UDID" "${media[@]:s:40}" || echo "addmedia batch $s failed"
done
