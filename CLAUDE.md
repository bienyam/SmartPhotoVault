# TidyAway — project notes for Claude

iPhone app for phone and cloud storage cleanup and archiving. Display name **TidyAway**; the repo, bundle id (`com.bienyam.SmartPhotoVault`) and IAP id (`com.bienyam.SmartPhotoVault.storagepro`) keep the old name on purpose.

## Product
- Goal: small versions on the phone, full resolution in iCloud, and a third-party store as a true archive that can be pulled back on demand.
- Archive destinations: drive plugged into the iPhone, Google Drive (Google sign-in), OneDrive and Dropbox (#59, #60, #73: uploaded without using iPhone space), home file server, iCloud Drive, another Apple Account, other Files locations. More "plugins" later, by demand.
- Tabs today: Free up, Archive, More. TidyAway 2.0 adds Memories as the second tab (see below). The line below is the original plan, kept for history.
- Tabs: Home, Clean, Archive, Archived, Ledger.
- Pricing (owner, 2026-11-21): generous free tier; Pro is $7.99 a month (com.bienyam.SmartPhotoVault.pro.monthly, group "TidyAway Pro") or $39.99 lifetime (com.bienyam.SmartPhotoVault.storagepro), both with Family Sharing. A yearly plan with a free trial was added (com.bienyam.SmartPhotoVault.pro.yearly, #65, #91); prices and trials come from StoreKit. Never weekly subscriptions.
- Founder story (outreach decision, 2026-12-02): creator first emails tell Ben's own story (programmer and dad, iPhone always full of his kids' photos, deleting old photos never gave the space back, copies across phone, iCloud and Google were complicated and scary, TidyAway born out of necessity, most of it is free, not a storage company and doesn't want to be). The wording lives in `.claude/skills/tidyaway-creator-outreach/SKILL.md`; use that skill for any creator outreach.
- Owner prefers brief, direct updates and iterating in small steps.

## Simplify redesign (approved by the owner 2026-11-21)
Plan: `TidyAway_Simplify_Plan.html`. All ★ recommendations approved:
- Three tabs: **Free up** (launch tab: one "Free up space" button, then Large videos, Duplicates, Screenshots, More types), **Archive** (Move out / Get back), **More** (Activity, TidyAway Pro, Tips, Help & privacy). One route to each screen, one word per thing ("Duplicates").
- Headlines are actions, never instruction pages. Extra detail goes behind an (i) popover.
- Rescue flow: list sorted by size, Select all, one short sign-off and one Apple confirmation per batch, then a result screen explaining Recently Deleted (3 picture steps; no undocumented `photos-redirect://` link). Never say "freed" until space is actually back.
- Storage cost analysis is removed entirely (owner, 2026-11-21): no bill calculator, cost wizard or saved comparisons.
- Free: scan, all cleanup, restore, Activity, first 5 GB of archiving. Pro ($7.99 a month, about $24.99 a year, or $39.99 lifetime, Family Sharing on): see the product vision below. Prompt only quietly under More and inline when an archive passes 5 GB.
- Archive destinations in order: drive plugged into the iPhone (format/read-only/space checks, NTFS explained, iOS 18 Files Erase → ExFAT), Google Drive via Google sign-in with the `drive.file` scope, then a free "TidyAway Receiver" desktop app (Windows first) paired by a 6-digit code. NAS only via Files "Connect to Server" for now. No storage brand recommendations, one neutral (i) tip.
- Archive destinations are add-only, with one exception (owner, 2026-11-29): Get back › Duplicate copies may delete extra copies of an item archived more than once, only ones the person picks, after a sign-off, always keeping the first copy and checking it is still there first. Cloud copies go to the service's bin; folder and drive copies are deleted for good. TidyAway never changes a copy.
- Before copying, already-archived items are flagged (same Photos item or same fingerprint): skip them, or switch on "Copy them again anyway".

## Product vision (approved by the owner 2026-11-21)
Doc: `TidyAway_Vision.html`. Promise: "One scan finds the junk you didn't know you were keeping. One tap clears it, safely." All 7 ★ decisions approved:
- One scan builds a **storage report**: hero "X GB of junk, room for about N photos", groups by confidence, each with one action. **Sure** (exact copies, old screenshots/recordings, black or accidental frames, burst leftovers) may come pre-selected for one-tap clear with Keep overrides. **Likely** (memes/chat images, receipts/documents, near-identical shots with best kept, blur) and **Your call** (make smaller, old photos to archive) are never pre-selected; review by swipe.
- Every suggestion says why; favorites and edited photos are always kept. Say "old", never "never viewed" (iOS has no last-viewed date). Finish line: empty Recently Deleted, then show the storage bar update.
- Free finds everything and lets people clear Sure junk themselves. Pro does the work: one-tap smart clean of Likely groups, Make smaller (opt-in, original archived first), move old photos out, unlimited archive, monthly tidy-up. Charge for labour saved, never for the exit.
- Pricing adds a yearly plan of about $24.99; never weekly.
- Cut: Analyze selected files, Advanced analysis and saved comparisons, the bill check, the one-file iCloud Drive tool (now steps in "Where your storage goes"). All archive destinations stay; a plugged-in drive is listed first.
- AI checks run on device on thumbnails (Vision); calibrate thresholds on the owner's library on his iPhone, nothing uploaded. iCloud-only sizes use the undocumented `fileSize` value for now; replace if App Review objects.
- **Next release: storage setup advisor.** Two or three well-chosen questions about which services the person uses (iCloud, Google Drive, a drive), then a recommended setup (for example archive to Google Drive, full-size in iCloud, smaller copies on the phone) and the shortest path to configure it in the app. Not a monthly-cost calculator.
- Quality gate: an automated UI crawler (`UITests/CrawlerUITests.swift`) taps every control on every screen with sample data and reports dead buttons, dead ends and tap depth. Run it before each TestFlight build.

## 1.0.1 design (approved by the owner 2026-11-25)
Mockup: `C:/Projects/Tideway/mockups/1.0.1/v101-final-mockup.html`. Built on `release/1.0.1`; draft PR #82 into main waits for the owner's go-ahead.
- **Free up:** one hero card with the Storage Score ring (`StorageScore`: free ÷ total × 4, capped at 100, bands A to E, green and amber only) and the storage bar (Photos measured, the rest "worked out"). Fixed backdrop, frosted header, a gear to More. "Ready to tidy" has three shelves (Safe to clear / Worth a look / Move it, keep it), each group once as a row. Total, "Review and free space" and the Storage Checkup link are docked above the tab bar. The pills, the suggestion, every group, Recently Deleted, the iCloud note, Scan details and Check again are all still there.
- **Storage Checkup** (`StorageCheckup.swift`): guided steps with Settings paths as text only. Never `prefs:` links, never restart advice (guideline 2.4.4). It re-measures free space and says "Free space rose X", never "TidyAway freed".
- **More, option C:** plan card with Restore Purchases, Stay on top, one Tips row (all tips behind it), Display › Appearance (Same as iPhone / Light / Dark via `AppearanceStore`), Help (Help & FAQ, Privacy, Contact us, Rate), version line.
- **Free vs Pro, option B** (`ProGate`): Pro = smart picks on Free up, Smart Pro, Archive groups and album/place filters, unlimited archive, extra check-ins. Free = by-type lists, 5 GB, every destination, verified delete, Get back, Activity, preview, favorites protection, Storage Checkup. Pro items stay visible with a PRO badge and open the half sheet (`ProFeatureSheet`), never at launch. Prices and trials come from StoreKit, never hard-coded.
- **Grandfathering** (`Grandfather`): installs that started on 1.0 keep smart picks free for good. On iPhone `AppTransaction.originalAppVersion` is the build number (1.0 builds are 100 to 194), and the sandbox always reports "1.0", so it is ignored there; the backup is 1.0 data present the first time 1.0.1 opens.
- **Preview before delete** (`PreviewViewer.swift`): free for everyone, and there is no Delete in the viewer, its info sheet or its menu.
- UI tests: `--pro`, `--grandfathered`, `--reset-checkup` launch flags. The simulator job runs about 45 UI tests and needs its longer timeout.

## 1.0.1 round 2 (owner feedback, approved 2026-11-25)
Mockup: `C:/Projects/Tideway/mockups/1.0.1/v101-feedback-mockup.html`. Branch `feat/v101-round2`.
- **Score card:** ring, grade, "X of Y used", the bar and a one-line legend only. Every explanation sentence lives in the ⓘ sheet (`ScoreInfoSheet`, three sections that open in place). Bar colors follow iPhone Storage: `Brand.storagePhotos` (yellow), `Brand.storageRest` (gray, striped), `Brand.storageFree` (the empty track).
- **Snapped and forgot** (was Receipts & documents; group id stays `expired`; subtitle "Receipts, tickets, papers"; renamed 2026-12-04 for 1.0.2): needs a paper label (`CleanupGrouper.paperLabels`), a ticket counts only with one, no parking lots or number plates, no photo with a face of any size (`PhotoInsight.anyFace`; older results get a face-only check and stay out until checked), over 3 months old.
- **Worth a look** rows are picture cards (`TidyPhotoCard`), one per row, with the PRO badge and the same half sheet. Archive is unchanged.
- **Help & FAQ and Privacy** are accordions (`AccordionText`): closed to begin with, one open at a time, every paragraph word for word.
- **Not backed up check** (`BackupCheck`, `BackupAlert`): after the sign-off and before Apple's confirmation, every time, when a selected item has no verified archive record. Copy first sends only those items to Archive; Delete anyway goes on. Skipped for Duplicates and Already archived (`DeleteFlow`). iCloud Photos never counts as a backup. A photo edited after it was archived is NOT backed up (`BackupLedger.covers`: same kinds of files as were copied, and not changed in Photos since the copy was recorded). Tapping outside the alert is Cancel: nothing is deleted.
- **Rating prompt** (`RatingPrompt`): Apple's own prompt, once, after the second finished cleanup or archive, only when a result screen closes. Never in UI tests.

## TidyAway 2.0 "Memories" (approved by the owner 2026-12-01)
Spec `reports/next-version-memories-spec.md`, plan `reports/next-version-memories-plan.html`, research `reports/photo-memories-painpoints-2026-12.md`, build log `reports/memories-build-log.md` (on `memories/1.1`).
- One release with the full Phase 1 ("I don't want to publish bits and pieces"): Memories tab second in the bar, Years, events and trips, children (album or hand-picked, ages, milestones), child page (Vault) and viewer, Best of the year review (about 60 per child per year), Save to my drive, Bring back, Make room, Children & privacy with erase. No face matching; Phase 2 (face matching, music, birthday reminder) stays out.
- Owner approved: the name TidyAway 2.0 "Memories", the six mockup changes, the Best of the year review design, "picked folder plus path" for Files destinations, and the `ArchiveEngine` extraction (#103).
- Built on the integration branch `memories/1.1` (#102 to #124, #126 merged there, not into main). `MARKETING_VERSION` stays as it is until the release is prepared (1.0.2 ships from main first); set it to 2.0 then and flag it.
- Events are named by moment or date, never by place (no place names in Phase 1). Make room rows start unticked.
- Stacked PRs: retarget the next PR to the integration branch before merging and never delete a base branch (`--delete-branch` closed #105 once). Pushing many stacked branches restarts every PR's CI; one release build on the top of the stack is the compile check.

## Dev round from the Cleanup comparison (approved by the owner 2026-12-02)
Ben tested Codeway's "Cleanup: Phone Storage Cleaner" (App Store id 1510944943) and found it simpler, faster and better at finding duplicates and similar shots. Research and the full list: side-session notes `dev-round-proposal.md`, `cleanup-*.md`, `tidyaway-code-audit.md` (outside the repo). Approved, in build order, built on main (1.0.3) and merged forward into `memories/1.1`:
1. Fast scan: metadata first, full-file hash only for items whose size matches another, saved fingerprints, PhotoKit change history for rescans, no per-item main-thread work. Deleting a duplicate still needs a byte-exact match.
2. Branded launch screen (no blank flash) with a short logo animation.
3. Scan during the welcome: Photos access asked during the story, the real scan runs behind the slides, Free up opens with numbers ready.
4. Similar photos across the library (Vision feature prints in time windows) with a better best shot (eyes open, sharpness, iOS 18 aesthetics); never pre-selected; thresholds calibrated on the owner's phone.
5. Make smaller straight from Large videos: Low / Medium / High with a before and after size; the original is archived in the same flow, then removal is offered with the usual sign-off. Stays Pro.
6. Live Photo to still: a new photo-only copy, the original removed with the sign-off and Apple's confirmation; a "Your call" group, never pre-selected, Shared Library items skipped. Free one at a time, Pro for one tap on all.
7. Free up redesign (one hero number, tiles with count and size, verb buttons such as "Delete 2.1 GB", photo grids, swipe review): mockup first, then the owner approves each change.
8. Pro: 7-day trial on the yearly plan shown with a timeline and a reminder before billing; Pro offered right after the storage report next to the groups it does; one gentle pulse on Pro entry points. Still no weekly plan, no launch paywall, no limits on deleting.
9. Duplicates keep the oldest copy (favorites still always kept).
10. The "not backed up" alert is skipped for screenshots and screen recordings.
11. Logo rethink: three simple directions as mockups; nothing changes until the owner picks.
Owner emphasis (2026-12-02): navigation flow and simplicity is where Cleanup is ahead ("a mature, well-oiled machine"); spend real time on it, and show flow and screen mockups before building any visible change.
Owner mockup notes (2026-12-02): the first-launch slideshow highlights the features, animated yet professional (top priority; it can reuse the walkthrough video); the space-to-clear number stays at the top of Free up with a button to a stats and analysis page; the 7-day trial stands out with pulsing buttons; every category shows its size and count; Make smaller works on one video or a batch. The trial is not offered at the end of the welcome (owner: "No, only later"); no paywall at launch stands.
Owner (2026-12-02): after Photos access, a short professional training video shows how the main features work (it plays while the scan runs), with a longer walk-through by module (Make smaller, archiving, getting pictures back, choosing storage, the other main features). "Speed is everything": long work runs in the background so nobody waits.
Free up decisions (owner, 2026-12-03: "Yes, all four", mockup `mockups/1.0.3/navigation-mockup.html`, built in #136 and #137): D1 the welcome asks for Photos access on slide 1 and the real scan runs behind the slides. D2 Free up is one hero number, six tiles with count and size, and one button; the ring becomes a small grade badge; Recently Deleted, the iCloud note, Scan details, Check again and Storage Checkup move into one slim row under the tiles; nothing is removed. D3 exact byte-for-byte duplicate groups open with the extra copies ticked (see Rules). D4 after a delete the result screen offers the next-biggest group; Done still goes back to Free up.
Launch and welcome (#136, D1 approved by the owner 2026-12-03, "Yes, all four"):
- Launch screen: solid tangerine (`LaunchBackground`, `Brand.launchBackground`) with the cream tidy-grid mark (`LaunchMark`, 220 pt) centred; no white or cream flash.
- Opener v4 (`LaunchSplash`, mockup `mockups/1.0.3/launch-mockup-v4.html`): about 7 s on first launch and on the first launch after each update (`openerPlayedVersion`, by marketing version), about 1 s otherwise (mark, name, fade). Thirteen bundled stock crops (`Assets.xcassets/Opener`, licensed Adobe Stock, never the user's own) drift in, glide into the mark and turn cream; then "TidyAway" and the short tag line "We just keep it tidy." Tap anywhere skips; Reduce Motion gets the still one. Smooth cubic-bezier eases only, no springs or bounce (the owner called springs jerky).
- Welcome: four slides. Photos access is asked on slide 1 ("Allow photo access", no Skip on that slide); the real scan (`startDuplicateScan`) starts the moment access is granted and a strip on slides 2 to 4 follows it ("found", never "freed"); refused access carries on to Free up's Settings card; no paywall or trial after it. `TrainingVideo.afterPhotoAccess` is the hook for the training video.
Skipped: email cleaner (frees Gmail, not phone space; Gmail scopes need Google's restricted review), contacts merge, secret vault, widgets.

## Rules that must hold
- **HARD RULE (owner, 2026-11-21): never remove, hide or change an existing shipped feature unless that specific change is the intent of the task and the owner has asked for it.** A broad approval ("go with all ★", "trim the list") does not cover dropping a working feature; name each removal on its own and get a yes. Concrete trigger: PR #40 hid the "Other Files location", "Home file server" and "Another Apple Account" archive destinations as part of a bundled "trim destinations" decision, and the owner found them gone in TestFlight. They are restored and guarded by `testEveryArchiveDestinationIsStillOffered`. Before every PR, check the diff for anything removed or hidden that wasn't explicitly asked for.
- **HARD RULE (owner, 2026-12-04): an approved mockup is locked.** What ships must be identical to it. Approved copies live in `mockups/approved/` (`welcome-film-2026-12-04.html`, the first-launch film, six scenes including Memories; `launch-splash-2026-12-05.html`, the tile splash on every launch (v2: one continuous motion), which replaces the 7-second photo opener and makes Apple's launch screen plain tangerine). If anything has to differ (a platform limit, layout, timing, wording, pictures), tell the owner what differs and why before it ships; never work around it or assume. List every deviation in the PR. The theme (Brand colours), the logo art and the logo animation (that splash) are locked the same way (owner, 2026-12-04): animate the existing mark, never redraw or recolour it.
- **HARD RULE (owner, 2026-12-05): less text, everywhere.** Every screen gets a short, punchy line (witty is good) and the detail behind an (i) (`InfoDot`, `ShortLine` in `Sources/InfoDot.swift`). Nothing is lost: the old sentence moves into the (i). Approved copy: `mockups/approved/copy-less-text-2026-12-05.html`. Exempt: sign-off wording from `ACTION_AUTHORIZATION.md`, Apple's own prompts, and the locked splash, welcome and film words. Example names in mockups, sample data and tests: Abby and Milka.
- Sign-off before any copy, removal or restore: an unchecked acknowledgment and a disabled button. Wording comes from `ACTION_AUTHORIZATION.md` (short line, disclosure v2, full text behind (i)); do not reword it casually. One sign-off may cover a whole batch.
- Removal after archiving is switched on (owner, 2026-11-21: `RemovalAfterArchive.enabled`). It is offered only after a verified copy, removes only Photos items (never favorites or Files picks), and keeps the usual sign-off and Apple confirmation. Put-back is still unproven on a device; set the switch to false if a problem shows up.
- Category removal: nothing pre-selected (Select all is fine, the user taps it), favorites can't be picked, bursts stay review-only. One exception (owner, 2026-12-03, D3): an exact byte-for-byte duplicate group opens with its extra copies ticked; one copy always stays, favorites are never ticked, and the user can untick any. Look-alikes, screenshots and every other group still start unticked.
- Never remove favorites; always keep one copy of a duplicate group.
- Make smaller (Pro, owner 2026-11-30): only for videos with a checked archive copy, never favorites. A smaller HEVC copy (up to 1080p, at least 25% smaller, same length) is added to Photos first; the originals are removed afterwards with the usual sign-off and Apple's confirmation.
- Check before removal after archiving (owner 2026-11-30): an original is read again in full only if Photos says it changed within an hour before the copy finished or later (`ProofReading.fullReadEveryTime = false`); otherwise its files and size are checked.
- Activity log records approvals and outcomes without file names.
- Do not trigger a TestFlight upload unless the owner asks for a build.
- Only one agent changes the code at a time.

## Platform limits (already researched)
- Google Photos API cannot read an existing library; use Google Drive through Files.
- No API to toggle Optimize Storage.
- PhotoKit deletion syncs to iCloud, shows Apple's own confirmation, and items sit in Recently Deleted for 30 days.
- Messages "Large Attachments" and Apple's face groups are not available to apps; Photos does not record the source app (memes are a heuristic, review-only).

## Design
Brand set by the "tidy grid" app icon (owner, 2026-12-03; replaced the Sweep icon for the release that ships 2.0 Memories with the dev round): a tangerine square with cream rounded squares, loose ones on the left snapping into a neat 3x3 grid with one cell still empty. Mess becoming order, one shape, like Cleanup's sparkle says clean. The logo stays flat; in the launch and welcome animation the loose squares are real (stock) photos flying into the grid. `BrandMark` uses the same art. All colours live in `Sources/Brand.swift`: primary tangerine `#C8501F` (dark `#FF8A5C`), cream background `#FFF7EE`, peach surface `#FFE7D3`, green only for safe/done, amber for cautions, never red. Never add colour literals; add a `Brand` role instead. Wordmark is **TidyAway** (capital T and A). Calm, "rescue" tone. Icon source art lives outside the repo (`promo/`, untracked); export at 1024×1024 RGB with no alpha.

## Build and CI
- Swift/SwiftUI, PhotoKit, SQLite (`InventoryStore`), XcodeGen (`project.yml`), iOS 17 target.
- `.github/workflows/ios.yml`: package checks and simulator tests including UI tests. One simulator step has a 5-minute timeout that sometimes flakes; re-run failed jobs.
- `.github/workflows/app-store.yml`: screenshots on PRs; `workflow_dispatch` with `upload: true` on main signs and uploads to App Store Connect. Build number is `run_number.run_attempt`.
- TestFlight: internal group **TidyAway Testers** has automatic distribution for Xcode builds, so every upload reaches testers.
- The Photos-permission UI tests (`testPrepareFullPhotoAccess`, `testDeniedPhotosAccessShowsSettings`) occasionally time out on the system dialog; re-run before investigating.
- UI tests launch with `--skip-welcome`; `--demo` uses sample data; `--reset-welcome` shows the welcome screen. They skip the launch splash (also with `--ui-fast`) unless `--show-opener`.
- Work in small PRs, squash-merge when CI is green.

## Status
Merged: rename and icon, welcome screen and tabs, duplicate removal with sign-off, Archive tab filters and review, encryption declaration (#16, `ITSAppUsesNonExemptEncryption: false`), Archived tab with restore plus Ledger tab (#18), Clean tab categories by type (#21: screenshots, GIFs, bursts, Live Photos, slo-mo, time-lapse, panoramas; review-only), "Maybe saved from chats or the web" heuristic and Messages attachments guide (#22), Sweep app icon (#23), TidyAway Pro on Home and Ledger (#24), Archive album and place filters, video suggestions and single-file video archiving (#25), category removal with sign-off (#26), brand colours and refined icon (#27).
Simplify redesign merged 2026-11-21:
- #31 scan results survive library changes; batch duplicate removal; honest Recently Deleted wording.
- #32 three tabs (Free up, Archive, More), cleanup lists with Select all and the short sign-off, result screen; redundant screens removed.
- #33 ProStore (app-wide, launch-time update listener), 5 GB free archive, Pro gates on album/place filters, Advanced analysis and saved comparisons. StoreKit calls hang headless in CI, so the purchase is tested only on a device.
- #34 archive folder check on pick (NTFS, FAT32, read-only, free space, test write); a drive plugged into the iPhone is the first destination.
- #35 progressive scan: biggest items first, partial results every ~1.5 s, deleting allowed during a check.
1.0.1 (#82 to #89: Storage Score, Storage Checkup, More option C, free vs Pro option B, grandfathering, preview before delete, round 2 feedback) is live on the App Store (id 6836546403).
1.0.2 merged on main (#91 to #101: yearly plan, store and safety fixes, long-video alert, lists kept in sync with Photos, duplicate archive copies, Large files in Files, Make smaller). `MARKETING_VERSION` on main still reads 1.0.1.
Open: #90 (Windows PC guide for NTFS drives), #125 (UI-test runner Photos string for promo capture; do not merge without Ben), #81 (store pictures, draft, do not merge). #9 and #10 are older PRs from a previous agent that overlap main; close only if confirmed superseded.

Scans saved before #21 or #25 show "Scan again" for categories or album/place filters. Location is stored rounded to about 1 km; the privacy text says so.

## Next
1. Owner runs `PHONE_TEST_CHECKLIST.md` on a physical iPhone with throwaway items, including a USB-C drive and the Pro sandbox purchase.
2. Owner: add a bank account and W-9 in App Store Connect so the Paid Apps Agreement goes active (needed even for sandbox purchases). Both Pro products exist; each needs a review screenshot and goes to review with the first app version.
3. Google Drive connection built (Google Cloud project `tidyaway`, iOS OAuth client for com.bienyam.SmartPhotoVault, `drive.file` scope, consent screen in Testing with the owner as the only test user). Before public launch: publish the consent screen (needs a privacy policy URL and app home page on the Branding page) and verify with Google. Uploads stream in 8 MB pieces with no local copy (#42).
4. TidyAway Receiver desktop app (Windows first): prototype after phone testing.
5. Fix whatever phone testing finds.
6. Ship 1.0.2 from main, then prepare TidyAway 2.0 "Memories" from `memories/1.1`.
7. Build the approved dev round (section above), one small PR per item.
Creator outreach is active (HQ page in `hq/`, the outreach skill); promo video work lives in `promo/` (untracked).

Owner to-dos: trademark clearance for the name, consider making the repo private, counsel review of the `ACTION_AUTHORIZATION.md` wording (including disclosure v2).
