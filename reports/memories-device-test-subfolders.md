# Device test: saving into sub-folders (TidyAway 2.0 "Memories", Phase 0.1)

**Decided 2026-12-01:** "Picked folder plus path". Only Part A is needed; Part B is skipped.

**For:** Ben, on his iPhone. **Why:** Memories will save into readable folders such as `TidyAway/Abby/2026/First steps/` (spec 4.1). Before any Memories screen relies on that, we need to know that every destination can copy into a folder several levels deep, check the copy later, and bring it back. This is risk R3 in the spec.

**Build:** Part A works on the **TestFlight build you already have** (1.0.1 or the 1.0.2 build): it uses the shipped Archive tab, pointed at a folder you make by hand. Part B needs a test build from the Memories branch and is only run if Part A or the design calls for it (see the end).

**Use throwaway items only.** Take 4 photos of a wall, one Live Photo, and one 10-second video. Favorite one of the photos.

## Part A: nested folders, shipped app

For each destination you use, first make the folders by hand (in the Files app, or on the service's website), three levels deep: `TidyAway test › Abby › 2026 › First steps`. Then:

1. Archive tab › Move out › choose the destination › choose the **deepest** folder (`First steps`).
2. Pick 2 photos, the Live Photo and the video. Sign off, copy. Every item says verified.
3. **Close TidyAway completely** (swipe it away). For the drive: unplug it, wait 10 seconds, plug it back in. For the home server: turn Wi-Fi off and on.
4. Open TidyAway › Archive › Get back. Open today's date. The 4 items are listed with their thumbnails.
5. Put the Live Photo and the video back to Photos. They appear in Photos, the Live Photo still moves, the video plays and keeps its date.
6. Free up space on iPhone for the 2 photos (sign off, allow Apple's prompt). Only those 2 go to Recently Deleted; the favorite stays. This step re-checks each copy on the destination first, so a pass here means the deep folder can be read again.
7. On a computer or the service's website, open `TidyAway test/Abby/2026/First steps/` and confirm the original files are there with normal names.

| Destination | Copy (2) | Listed after relaunch (4) | Back in Photos (5) | Re-check and free up (6) | Readable on computer (7) | Notes |
|---|---|---|---|---|---|---|
| Drive plugged into this iPhone (USB-C) | ☐ | ☐ | ☐ | ☐ | ☐ | |
| Home file server (SMB) | ☐ | ☐ | ☐ | ☐ | ☐ | |
| iCloud Drive | ☐ | ☐ | ☐ | ☐ | ☐ | |
| Google Drive | ☐ | ☐ | ☐ | ☐ | ☐ | |
| OneDrive | ☐ | ☐ | ☐ | ☐ | ☐ | |
| Dropbox | ☐ | ☐ | ☐ | ☐ | ☐ | |
| Other Files location / Another Apple Account (optional) | ☐ | ☐ | ☐ | ☐ | ☐ | |

Also note, per destination: anything slow, any sign-in asked again, and any error text word for word (a screenshot is best).

## What the answers change

- **All pass:** Memories saves into sub-folders exactly as designed. Nothing changes.
- **A drive or the server fails at step 4 or 6** (the folder can't be found again): Memories will remember the folder you picked (already proven in 1.0.1) plus the path inside it, rather than the deep folder itself. This is the spec's fallback (4.2); the engine is being built so either way slots in without changing any screen.
- **A cloud fails at step 2** (deep folder refused): Memories will make fewer levels for that service (for example `TidyAway/Abby 2026 First steps/`), and I'll bring you the exact folder names to approve first.

## Part B (only if needed): folders TidyAway makes itself

Part A uses folders you made. Memories will make its own (`Abby`, `2026`, `First steps`) inside the one you pick. The spec's first choice is to remember each deep folder TidyAway makes; that is the part only Part B can prove. **Proposed change, needs your yes:** always remember the folder you picked plus the path inside it (the spec's fallback, 4.2). Part A already proves that, so Part B would not be needed. Say "picked folder plus path" or "run Part B". If you'd like extra certainty, I can add a small test-only "Sub-folder check" under More (visible only in TestFlight builds, never to App Store customers) and you'd run the same 7 steps with it. That needs a TestFlight build from the Memories branch, which only happens if you ask.

Send back: the filled table and any screenshots of errors.
