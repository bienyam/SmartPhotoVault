#!/bin/bash
# Seeds the simulator's Photos library for the seniors walkthrough (promo/seniors-video/board.md, section 5),
# run 3: a GB-scale library so every Free up row shows real, realistic numbers (Ben's notes 3 and 5, 2026-12-02).
# The numbers on screen stay real app output; nothing is painted on.
#
# Photos are only the ones pinned in seniors-photos.tsv: CC0 / public domain, objects and scenery only, each one
# checked by eye for people, hands, faces, names and logos before it was pinned, and credited in credits.csv.
# Everything else is made by us (make-screens.py, ImageMagick, ffmpeg) with made-up data: no people, names,
# numbers, emails, logos or brands.
#
#   old photos (2+ years)  59 pinned (one is the hero cake for Get back), 770-1470 days back, for the archive
#   recent photos          the rest of the pinned photos, 6-600 days back
#   duplicates             10 exact copies of recent photos (byte-identical, camera names only)
#   look-alikes            6 sets of 3 frames a second apart (12 extras)
#   blurry / dark / accidental   15 / 14 / 14 frames, plus 3 videos under 2 seconds
#   receipts & documents   12 photos of made-up receipts and printed pages on a table, 4-20 months old
#   screens & slides       10 photos of a chart on a monitor
#   screenshots            50 made-up phone screens (make-screens.py), 40 over 30 days old
#   GIFs, panoramas        8 small animations; 6 wide crops of lake and snow photos (8000 x 2000)
#   large videos           10 slow pans, about 200-700 MB each at 40 Mbit/s: "Graduation" and "Wedding" (the two
#                          largest, recent), 3 more recent, and 5 older than 2 years for the archive
#   all photos are phone-sized (grain.py, about 3-4 MB) and every file is renamed IMG_4xxx in date order.
#
#   seed-seniors.sh <simulator-udid> <work-dir>
#   SCALE=0.6 shrinks every video (for a runner short of disk); the default is 1.
set -uo pipefail
UDID="$1"
OUT="$2"
SCALE="${SCALE:-1}"
HERE="$(cd "$(dirname "$0")" && pwd)"
mkdir -p "$OUT/raw" "$OUT/lib" "$OUT/clips" "$OUT/made"
echo "file,title,creator,license,source" > "$OUT/credits.csv"
: > "$OUT/sizes.txt"

ago() { date -u -v-"$1"d -v"$2"H -v"$3"M +"%Y:%m:%d %H:%M:00"; }
setdate() { exiftool -q -overwrite_original "-AllDates=$2" "$1" || true; }

# 1. The pinned photos.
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
      setdate "$dest" "$(ago $(( 770 + old_n * 12 )) $(( 9 + old_n % 9 )) $(( (old_n * 7) % 59 )))"
      old_n=$((old_n + 1)) ;;
    video*) : ;;  # stills for the large videos only; not added to Photos
    *)
      setdate "$dest" "$(ago $(( 6 + recent_n * 10 )) $(( 10 + recent_n % 8 )) $(( (recent_n * 11) % 59 )))"
      recent_n=$((recent_n + 1)) ;;
  esac
done < "$HERE/seniors-photos.tsv"
echo "downloaded $got pinned photos (old $old_n, recent $recent_n)" | tee -a "$OUT/sizes.txt"
[ "$(ls "$OUT"/lib/hero-*.jpg 2>/dev/null | wc -l)" -eq 1 ] || { echo "No hero cake"; exit 1; }

# 2. Look-alike sets: each alike photo plus 2 frames a second later, slightly reframed.
n=0
for base in "$OUT"/lib/alike-*.jpg; do
  stamp=$(exiftool -s3 -DateTimeOriginal "$base")
  for k in 1 2; do
    out="$OUT/lib/alikeframe$n-$k.jpg"
    magick "$base" -gravity center -crop "$(( 100 - k ))%x$(( 100 - k ))%+$(( k * 3 ))+0" +repage \
      -modulate "$(( 98 + k )),100,100" -quality 92 "$out"
    setdate "$out" "${stamp%:*}:0$k"
  done
  n=$((n + 1))
done

# 3. Blurry: out-of-focus copies of 15 recent photos.
i=0
for f in "$OUT"/lib/recent-*.jpg; do
  [ "$i" -ge 15 ] && break
  out="$OUT/lib/blurry-$i.jpg"
  magick "$f" -blur 0x90 -quality 92 "$out"
  setdate "$out" "$(ago $(( 4 + i * 23 )) 13 $i)"
  i=$((i + 1))
done

# 4. Too dark to see (14) and accidental pocket frames (14).
for i in $(seq 0 13); do
  out="$OUT/lib/dark-$i.jpg"
  magick -size 3024x4032 xc:"#050404" -attenuate 0.15 +noise Gaussian -blur 0x2 -quality 88 "$out"
  setdate "$out" "$(ago $(( 3 + i * 19 )) 22 $i)"
  out="$OUT/lib/pocket-$i.jpg"
  magick -size 756x1008 plasma:"#3a2a1e"-"#0c0907" -resize 3024x4032 -blur 0x24 -attenuate 0.25 +noise Gaussian \
    -modulate 70 -quality 88 "$out"
  setdate "$out" "$(ago $(( 6 + i * 17 )) 17 $i)"
done

# 5. Receipts and printed pages on a table (12), and a chart on a monitor (10): photos, not screenshots.
python3 "$HERE/make-screens.py" --papers "$OUT/made" 12
python3 "$HERE/make-screens.py" --slides "$OUT/made" 10
i=0
for f in "$OUT"/made/paper-*.jpg; do mv "$f" "$OUT/lib/paper-$i.jpg"; setdate "$OUT/lib/paper-$i.jpg" "$(ago $(( 125 + i * 41 )) 11 $i)"; i=$((i + 1)); done
i=0
for f in "$OUT"/made/slide-*.jpg; do mv "$f" "$OUT/lib/slide-$i.jpg"; setdate "$OUT/lib/slide-$i.jpg" "$(ago $(( 20 + i * 37 )) 15 $i)"; i=$((i + 1)); done

# Phone-sized files for every camera photo (duplicates are copied after, so they stay byte-identical).
ls "$OUT"/lib/*.jpg | xargs -P 4 -n 8 python3 "$HERE/grain.py" >> "$OUT/sizes.txt" 2>&1 || true
for f in "$OUT"/lib/dup-*.jpg; do cp "$f" "${f%.jpg}-again.jpg"; done

# 6. Screenshots (50, made by us): PNG at the iPhone 17 Pro screen size, marked the way iOS marks a screenshot.
python3 "$HERE/make-screens.py" "$OUT/made" 50
i=0
for f in "$OUT"/made/screen-*.png; do
  if [ "$i" -lt 40 ]; then days=$(( 35 + i * 16 )); else days=$(( 1 + (i - 40) * 2 )); fi
  out="$OUT/lib/shot-$i.png"
  mv "$f" "$out"
  exiftool -q -overwrite_original "-UserComment=Screenshot" "-AllDates=$(ago "$days" $(( 8 + i % 12 )) $(( (i * 13) % 59 )))" "$out" || true
  i=$((i + 1))
done

# 6b. Panoramas (6): wide crops of lake and snow photos, 8000 x 2000, dated recent (Photos files that shape as a
# panorama: probe run 46933944354).
i=0
for f in $(ls "$OUT"/lib/old-lake*.jpg "$OUT"/lib/old-snow*.jpg 2>/dev/null | head -6); do
  out="$OUT/lib/pano-$i.jpg"
  magick "$f" -gravity center -crop 100%x30%+0+0 +repage -resize '8000x2000!' -attenuate 0.4 +noise Gaussian -quality 92 "$out"
  setdate "$out" "$(ago $(( 15 + i * 47 )) 12 $i)"
  i=$((i + 1))
done

# 7. GIFs (8): small looping animations, the kind saved from a chat.
for i in $(seq 0 7); do
  out="$OUT/lib/gif-$i.gif"
  c1=$(echo "#ffd45e #c8501f #2f6f4f #2f7dd1 #e7a17a #9bbf6a #d9a441 #8badca" | cut -d' ' -f$(( i + 1 )))
  frames=()
  for k in 0 1 2 3 4 5; do
    frames+=( \( -size 480x480 xc:'#fff7ee' -fill "$c1" -draw "circle 240,240 240,$(( 120 + k * 12 ))" \
      -fill '#ffffff' -draw "circle $(( 160 + k * 30 )),200 $(( 160 + k * 30 )),180" \) )
  done
  magick -delay 12 "${frames[@]}" -loop 0 "$out"
  setdate "$out" "$(ago $(( 9 + i * 31 )) 19 $i)"
done

# 8. Large videos: slow pans at 40 Mbit/s with fine film grain (so the bitrate holds), sized in MB.
# The probe (run 46933944354) measured 3 s of encoding per second of this video, so each clip encodes one 15 s
# piece (about 76 MB) and repeats it (a stream copy) up to its size: the pan restarts every 15 s, unseen in the film.
mk_clip() { # <photo> <MB> <out> <days-ago> <title>
  local piece="$3.piece.mp4" list="$3.list.txt" reps
  ffmpeg -loglevel error -y -loop 1 -i "$1" -t 15 \
    -vf "scale=1080:1920:force_original_aspect_ratio=increase,crop=1080:1920,zoompan=z='min(zoom+0.0004,1.15)':d=1:s=1080x1920:fps=30,noise=alls=10:allf=t+u,format=yuv420p" \
    -c:v libx264 -preset ultrafast -b:v 40M -minrate 40M -maxrate 40M -bufsize 40M -g 60 "$piece"
  reps=$(python3 -c "import os; print(max(1, round($2 * $SCALE * 1e6 / os.path.getsize('$piece'))))")
  : > "$list"
  for _ in $(seq 1 "$reps"); do echo "file '$(basename "$piece")'" >> "$list"; done
  ffmpeg -loglevel error -y -f concat -safe 0 -i "$list" -c copy \
    -metadata creation_time="$(date -u -v-"$4"d +%Y-%m-%dT%H:%M:%SZ)" ${5:+-metadata title="$5"} "$3"
  rm -f "$piece" "$list"
}
clipjobs=()
clipjobs+=("$(ls "$OUT"/lib/videograd-*.jpg | head -1)|700|clip-graduation.mov|200|Graduation")
clipjobs+=("$(ls "$OUT"/lib/videowed-*.jpg | head -1)|650|clip-wedding.mov|420|Wedding")
k=0
for f in "$OUT"/lib/video-*.jpg; do
  mb=$(echo "500 250 220" | cut -d' ' -f$(( k + 1 ))); days=$(echo "58 121 260" | cut -d' ' -f$(( k + 1 )))
  clipjobs+=("$f|$mb|clip-recent-$k.mov|$days|"); k=$((k + 1))
done
k=0
for f in "$OUT"/lib/videoold-*.jpg; do
  mb=$(echo "470 420 380 340 300" | cut -d' ' -f$(( k + 1 ))); days=$(( 820 + k * 140 ))
  clipjobs+=("$f|$mb|clip-old-$k.mov|$days|"); k=$((k + 1))
done
started=$(date +%s)
for job in "${clipjobs[@]}"; do
  IFS='|' read -r src mb name days title <<< "$job"
  [ -f "$src" ] || { echo "no still for $name"; continue; }
  mk_clip "$src" "$mb" "$OUT/clips/$name" "$days" "$title" &
  while [ "$(jobs -r | wc -l)" -ge 2 ]; do sleep 2; done
done
wait
echo "videos encoded in $(( $(date +%s) - started )) s" | tee -a "$OUT/sizes.txt"
# Accidental: 3 videos under 2 seconds (a dim pocket shot).
for k in 0 1 2; do
  ffmpeg -loglevel error -y -f lavfi -i "color=c=0x2a2018:s=1080x1920:d=1.$(( 2 + k * 3 )),noise=alls=18:allf=t" \
    -c:v libx264 -pix_fmt yuv420p -metadata creation_time="$(date -u -v-$(( 14 + k * 40 ))d +%Y-%m-%dT%H:%M:%SZ)" \
    "$OUT/clips/clip-short-$k.mov"
done
rm -f "$OUT"/lib/video*-*.jpg
ls -l "$OUT"/clips | awk 'NR>1 {print "video bytes:", $5, $9}' | tee -a "$OUT/sizes.txt"

# 9. Camera-style names in date order (as an iPhone numbers them). The hero cake's name goes to hero.txt.
echo "camera_name,seed_name" > "$OUT/names.csv"
{
  for f in "$OUT"/lib/*.jpg "$OUT"/lib/*.png "$OUT"/lib/*.gif; do
    [ -f "$f" ] || continue
    printf '%s\t%s\n' "$(exiftool -s3 -d '%Y%m%d%H%M%S' -DateTimeOriginal "$f" 2>/dev/null || echo 0)" "$f"
  done
  for f in "$OUT"/clips/*.mov; do
    printf '%s\t%s\n' "$(exiftool -s3 -d '%Y%m%d%H%M%S' -CreateDate "$f" 2>/dev/null || echo 0)" "$f"
  done
} | sort | {
  num=4127
  while IFS=$'\t' read -r _ f; do
    [ -f "$f" ] || continue
    case "$f" in *.mov) ext=MOV ;; *.png) ext=PNG ;; *.gif) ext=GIF ;; *) ext=JPG ;; esac
    new="$(dirname "$f")/IMG_$num.$ext"
    mv "$f" "$new"
    echo "IMG_$num.$ext,$(basename "$f")" >> "$OUT/names.csv"
    case "$f" in
      */hero-*) echo "IMG_$num.$ext" > "$OUT/hero.txt" ;;
      */clip-graduation.mov) echo "IMG_$num.$ext" > "$OUT/graduation.txt" ;;
      */clip-wedding.mov) echo "IMG_$num.$ext" > "$OUT/wedding.txt" ;;
    esac
    num=$(( num + 2 ))
  done
}
echo "hero: $(cat "$OUT/hero.txt" 2>/dev/null), graduation: $(cat "$OUT/graduation.txt" 2>/dev/null), wedding: $(cat "$OUT/wedding.txt" 2>/dev/null)"

# 10. What went in, by group, for the notes.
python3 - "$OUT" <<'PY' | tee -a "$OUT/sizes.txt"
import csv, os, re, sys, collections
out = sys.argv[1]
names = {r["camera_name"]: r["seed_name"] for r in csv.DictReader(open(os.path.join(out, "names.csv")))}
groups = collections.OrderedDict()
for cam, seed in names.items():
    path = os.path.join(out, "clips" if cam.endswith(".MOV") else "lib", cam)
    key = re.sub(r"\d+$", "", seed.split("-")[0].split(".")[0])
    if key == "clip": key = "video-" + seed.split("-")[1].split(".")[0]
    if key == "dup" and "-again" in seed: key = "dup-copy"
    n, b = groups.get(key, (0, 0))
    groups[key] = (n + 1, b + os.path.getsize(path))
total = 0
for k, (n, b) in sorted(groups.items()):
    total += b
    print(f"{k:16s} {n:4d} files {b / 1e6:9.1f} MB")
print(f"{'all':16s} {len(names):4d} files {total / 1e9:9.2f} GB")
PY

shopt -s nullglob
media=("$OUT"/lib/*.JPG "$OUT"/lib/*.PNG "$OUT"/lib/*.GIF "$OUT"/clips/*.MOV)
echo "Adding ${#media[@]} files"
# In batches, so one bad file can't stop the rest.
for ((s = 0; s < ${#media[@]}; s += 40)); do
  xcrun simctl addmedia "$UDID" "${media[@]:s:40}" || echo "addmedia batch $s failed"
done
