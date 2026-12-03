#!/bin/bash
# Films the AI spot (promo/ai-spot/capture-spec.md, rev B) in two parts, so part 1 is uploaded before part 2 runs.
# Attempt 2's runner was lost mid-filming ("The hosted runner lost communication with the server") and nothing was
# uploaded, so attempt 3 splits the work, gives every test a watchdog, and guards the free space during the disk fill.
#
#   film-aispot.sh 1    off-camera receipt check and first look, then AS-1, AS-3, AS-2
#   film-aispot.sh 2    AS-7 (H2 steps with "Maya's wedding"), with the realistic ~6 GB-free disk fill
#
# Needs DEVICE_ID and NOTES in the environment.
set -uo pipefail
PART="$1"
mkdir -p build/promo-clips "$NOTES/logs"
touch "$NOTES/clip-starts.txt"

disk() { # <label>
  echo "$1 $(date -u +%FT%TZ) $(swift Scripts/promo/free-space.swift) df_kb=$(df -k "$HOME" | awk 'NR==2{print $4}') sim_data_kb=$(du -sk "$HOME/Library/Developer/CoreSimulator/Devices/$DEVICE_ID/data" | cut -f1)" | tee -a "$NOTES/disk.txt"
}

run_scene() { # <test> <clip name or "-"> [watchdog seconds, default 1200]
  local test="$1" clip="$2" limit="${3:-1200}" pid="" wd=""
  echo "START $test $(date -u +%FT%TZ)" | tee -a "$NOTES/progress.txt"
  if [ "$clip" != "-" ]; then
    xcrun simctl io "$DEVICE_ID" recordVideo --codec=h264 --force "build/promo-clips/$clip.mp4" &
    pid=$!
    sleep 2
    echo "$clip $(python3 -c 'import time; print(f"{time.time():.2f}")') $test" >> "$NOTES/clip-starts.txt"
  fi
  xcodebuild test-without-building -project SmartPhotoVault.xcodeproj -scheme SmartPhotoVault \
    -destination "platform=iOS Simulator,id=$DEVICE_ID" -derivedDataPath build/DerivedData \
    -only-testing:SmartPhotoVaultUITests/PromoCaptureUITests/$test \
    -resultBundlePath "build/results/$test.xcresult" CODE_SIGNING_ALLOWED=NO > "$NOTES/logs/$test.log" 2>&1 &
  local xb=$!
  # Watchdog: a test that hangs is stopped, so it can't eat the rest of the run.
  ( sleep "$limit"; if kill -0 "$xb" 2>/dev/null; then echo "WATCHDOG $test stopped after $limit s" | tee -a "$NOTES/progress.txt"; kill -INT "$xb"; sleep 20; kill -9 "$xb" 2>/dev/null; fi ) &
  wd=$!
  wait "$xb" || true
  kill "$wd" 2>/dev/null || true
  grep -E "^(MARK|NOTE) |error:|Test Case .*(passed|failed|skipped)" "$NOTES/logs/$test.log" | tail -60 || true
  if [ -n "$pid" ]; then
    sleep 1
    kill -INT "$pid" || true
    wait "$pid" || true
    cfr "$clip"
  fi
  echo "END $test $(date -u +%FT%TZ)" | tee -a "$NOTES/progress.txt"
}

# Re-time every frame in recorded order, then constant 30 fps (as in the workflow; the raw clip is kept).
cfr() { # <clip name>
  mkdir -p build/promo-clips/raw
  mv "build/promo-clips/$1.mp4" "build/promo-clips/raw/$1.mp4" || return 0
  ffmpeg -hide_banner -loglevel error -y -i "build/promo-clips/raw/$1.mp4" \
    -vf "setpts='if(eq(N\,0)\,PTS\,if(lt(PTS\,PREV_INPTS)\,PREV_OUTPTS+(1/30)/TB\,PTS+PREV_OUTPTS-PREV_INPTS))',fps=30" \
    -fps_mode cfr -c:v libx264 -crf 14 -preset veryfast -pix_fmt yuv420p "build/promo-clips/$1.mp4" || true
  ffmpeg -hide_banner -i "build/promo-clips/raw/$1.mp4" -vf showinfo -f null - 2>&1 | grep -o "pts_time:[0-9.]*" \
    | awk -F: -v c="$1" '{t=$2; if (NR>1 && t<p) printf "%s: timestamp stepped back at frame %d, %.2f s to %.2f s\n", c, NR-1, p, t; p=t}' \
    | tee -a "$NOTES/timestamps.txt"
}

# Attachments, durations and frame sheets for what has been filmed so far.
collect() {
  for r in build/results/*.xcresult; do
    [ -d "$r" ] || continue
    n=$(basename "$r" .xcresult)
    [ -d "$NOTES/$n" ] || xcrun xcresulttool export attachments --path "$r" --output-path "$NOTES/$n" || true
  done
  : > "$NOTES/durations.txt"
  for f in build/promo-clips/*.mp4; do
    [ -f "$f" ] || continue
    echo "$f $(ffprobe -v error -show_entries format=duration -of csv=p=0 "$f") s" >> "$NOTES/durations.txt"
  done
  python3 Scripts/promo/frame-sheets.py build/promo-clips "$NOTES" || true
}

status_bar() { # <time>
  xcrun simctl status_bar "$DEVICE_ID" override --time "$1" --dataNetwork wifi --wifiMode active \
    --wifiBars 3 --cellularMode active --cellularBars 4 --batteryState discharging --batteryLevel 82
}

if [ "$PART" = "1" ]; then
  export TEST_RUNNER_AISPOT_TOAST="$(cat build/promo-media/toast.txt)" TEST_RUNNER_AISPOT_GRADUATION="$(cat build/promo-media/graduation.txt)" TEST_RUNNER_AISPOT_ANNIVERSARY="$(cat build/promo-media/anniversary.txt)"
  echo "toast: $TEST_RUNNER_AISPOT_TOAST, graduation: $TEST_RUNNER_AISPOT_GRADUATION, anniversary: $TEST_RUNNER_AISPOT_ANNIVERSARY" | tee -a "$NOTES/setup.txt"
  status_bar 3:42
  # Off camera, before TidyAway's first look: the app's own recognition, run in this simulator on every receipt
  # crop; one landing crop per source is kept, the rest deleted (Apple's delete, accepted off camera).
  export TEST_RUNNER_AISPOT_PAPERS="$(cat build/promo-media/papers.txt)"
  run_scene testAS0PaperCheck - 600
  kept=$(grep -o 'papers kept: .*' "$NOTES/logs/testAS0PaperCheck.log" | head -1 | grep -o 'IMG_[0-9]*\.JPG' || true)
  echo "papers kept in the simulator: $(echo $kept)" | tee -a "$NOTES/setup.txt"
  mkdir -p build/promo-media/papers-kept
  for n in $kept; do cp "build/promo-media/papers/$n" build/promo-media/papers-kept/ || true; done
  magick montage build/promo-media/papers-kept/*.JPG -resize 300x300 -geometry +3+3 -tile 5x -label '%f' -pointsize 11 "$NOTES/seed-receipts-kept.jpg" || true
  # Off camera: the first check and on-device recognition, so the smart groups exist.
  run_scene test00Prepare - 2700
  run_scene testAS1Shelf       as1-worth-a-look
  run_scene testAS3SecondLook  as3-second-look
  # AS-2 really deletes the receipts (to Recently Deleted), so it is filmed after AS-1 and AS-3.
  run_scene testAS2Receipts    as2-receipts-delete
  collect
  ls -la build/promo-clips
fi

if [ "$PART" = "2" ]; then
  # AS-7: the H2 steps with the event "Maya's wedding", all-day, 3 days ahead, at 7:18 in the evening.
  export TEST_RUNNER_AISPOT_EVENT="Maya's wedding" TEST_RUNNER_AISPOT_BANNER_KEY="Maya"
  status_bar 7:18
  run_scene testH2Prep - 900
  # A realistic free-space reading (about 6 GB free) while the check-in is planned, as in the H2 runs.
  disk before-fill
  python3 Scripts/promo/fill-volume.py fill 6200000000 "$HOME/promo-fill.bin" | tee -a "$NOTES/disk.txt"
  disk after-fill
  # Guard: if free space falls under 3 GB (runner logs, recordings), the fill is released at once.
  ( while [ -f "$HOME/promo-fill.bin" ]; do
      kb=$(df -k "$HOME" | awk 'NR==2{print $4}')
      if [ "${kb:-0}" -lt 3000000 ]; then echo "GUARD free space $kb KB, releasing the fill" | tee -a "$NOTES/progress.txt"; rm -f "$HOME/promo-fill.bin"; fi
      sleep 10
    done ) &
  guard=$!
  trap 'rm -f "$HOME/promo-fill.bin"; kill $guard 2>/dev/null' EXIT
  run_scene testH2aCalendarEvent     as7a-calendar-event
  run_scene testH2CalendarCheckIns   as7b-checkins-calendar
  # Off camera: the check-in time moved to 3-4 minutes ahead, so the banner take launches before it.
  run_scene testAS7SetTime - 600
  run_scene testH2bCheckInBanner     as7-checkin-banner 1500
  python3 Scripts/promo/fill-volume.py free "$HOME/promo-fill.bin" | tee -a "$NOTES/disk.txt"
  disk after-free
  collect
  ls -la build/promo-clips
fi
exit 0
