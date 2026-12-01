# TidyAway 2.0 "Memories": build spec (working name was 1.1)

**Date:** 2026-12-01 · **Status:** approved with the mockup on 2026-12-01. Release: **TidyAway 2.0 "Memories"**, the full Phase 1 as one release (owner, 2026-12-01). Approved changes are marked **APPROVED CHANGE**. Original status: draft for the owner's approval. Nothing here is built. Nothing ships without the owner approving the mockup and this spec.
**Follows:** `reports/next-version-memories-outline.md` (approved outline), `reports/kids-memory-vault-idea.md`, `reports/photo-memories-painpoints-2026-12.md`.
**Grounded in:** the shipped code on `origin/release/1.0.1` (read with `git show`; no branch switched, no code changed).

How to read the labels in this document:

- **IN CODE** = I read it in the 1.0.1 source and cite the file.
- **ASSUMED** = my engineering judgment or an estimate. It must be measured or checked before it is relied on.
- **OPEN** = a decision or a check that belongs to the owner or to counsel.
- **MODIFIES EXISTING** = touches a shipped screen or behavior, so it needs the owner's explicit yes under the hard rule in `CLAUDE.md`.

## Approved changes to the mockup (owner, 2026-12-01: "Approve all six")

1. **Save to my drive** shows the unchecked sign-off tick (wording from `ACTION_AUTHORIZATION.md`) above "Save N items". The mockup had none.
2. **Bring back** shows the same sign-off tick. The mockup had none.
3. **Make room** uses the mockup's checklist layout, but with the shipped sign-off wording and the shipped checks (every copy proven again, one brought back as a test, Apple's own prompt). No new authorization text.
4. **Where to save** offers every existing destination (plugged-in drive first, Google Drive, iCloud Drive, Other Files location, Home file server, Another Apple Account, OneDrive, Dropbox where available), not only the four in the mockup.
5. **No "Ready for big days"** card on the home and no event-prep screen in 2.0 (Phase 2).
6. **Viewer:** no music toggle; Play with slow motion stays Pro; events show no place names.

**Best of the year review (owner, 2026-12-01: "Approve as described"; the mockup has no screen for it):** a "Best of 2026" pill on each child-year block (the current year free, other years PRO). It opens "Abby's best of 2026": "60 picked · tap to swap", a 3-column grid, each picture with its reason ("your favorite", "a milestone", "one of the sharpest"). Tapping a picture opens a swap sheet with up to 3 look-alike alternates or "Leave it out". One button, "Keep these 60", protects them, with the line "They stay on your phone in full quality and are never suggested for deleting." Best-of size: about 60 per child per year (question 13 settled).

---

## 1. Scope summary, and what is reused vs new

### 1.1 What the version adds

One new tab, **Memories**, that does the outline's four jobs:

1. **Organize.** Years, Events & trips, People (children), Milestones. All suggestions the parent confirms.
2. **Kids' Memory Vault.** One page per child: age-aware timeline, milestone cards, the best of each year, an immersive viewer.
3. **Archive on demand + bring back.** "Save this year / event / child's year to my drive" into readable folders, with an always-visible status and Bring back.
4. **Free up space.** "Make room" offers only what is safely saved, never the protected best, through the existing verified delete.

No server, no account, no new destination. Everything is on the phone and on the person's own storage.

### 1.2 Three findings from the code that shape the plan

1. **The copy and restore engines live inside views.** The three copy loops are private methods of `PhotoArchiveView` (`beginCopy`, `beginDriveCopy`, `beginCloudCopy` in `Sources/PhotoArchiveView.swift`), and each writes every item into **one** destination folder. The restore loop is a private method of `ArchivedDayView` (`Sources/ArchivedView.swift`). The low-level pieces they call are already reusable (`VerifiedArchive.copyEvery`, `GoogleDriveClient.streamUploadEvery`, `CloudArchive.uploadEvery`, `ArchiveRestore.toPhotos`). Archive on demand into `Child/Year/Event` folders therefore needs a small shared engine extracted from those three loops. This is the largest piece of "plumbing" work and the one with the most regression risk.
2. **A photo brought back is a new Photos item.** `ArchiveRestore.toPhotos` creates the item with `PHAssetCreationRequest`, so it gets a new `localIdentifier`. Anything keyed only by Photos ID (child, event, milestone, protected) would be lost on the delete-then-bring-back round trip. The data model below keys every memory item by its own ID and by the content fingerprint that `ArchivedRecord.digest` already holds.
3. **There is no face identity anywhere in 1.0.1, and the privacy policy says so.** `PhotoInsights.swift` only asks "is there a close face" (`VNDetectFaceRectanglesRequest`); `SmartPro.swift` scores face quality and open eyes and saves nothing. `PRIVACY.md` states the app "does not identify people" and "never keeps a picture". Child recognition is a real change of posture, not an extension, and it is the item that needs legal review (section 8).

### 1.3 File-level map

| Need | Reuse as is (IN CODE) | Change (MODIFIES EXISTING unless noted) | New file |
|---|---|---|---|
| Library facts (dates, place to about 1 km, albums, sizes, favorites) | `ScanSnapshot`, `AssetRecord`, `AlbumInfo` in `ScanRecords.swift`; `DashboardModel` in `PhotoInventory.swift` | none | none |
| Events & trips | `SmartGrouper.segments`, `SmartGrouper.trips`, `SmartGroup` in `SmartGroups.swift`; naming by `Recognition.moment` in `Recognition.swift` | none (read-only use) | `MemoryGroups.swift` (freezes accepted groups) |
| Scene labels, sharpness, brightness, look-alike chains | `PhotoInsight`, `InsightReader`, `InsightModel`, `InsightStore` in `PhotoInsights.swift` | none. A second, separate pass is added so `PhotoInsight.current` is **not** raised (raising it re-reads the whole library, see `InsightStore.load`) | `MemoryIndexer.swift` |
| Best shot within a look-alike set | `BestShot.pick`, `BestShotReader.score`, `ShotScore` in `SmartPro.swift`; `SmartGrouper.series/best` in `Recognition.swift` | none | `BestOf.swift` (year-level selection) |
| Verified copy | `VerifiedArchive.copyEvery`, `ArchiveItem`, `ArchiveFingerprint`, `ArchivePlan`, `ArchiveParts` | Extract the three copy loops from `PhotoArchiveView` into an engine that takes a folder **per item**. Behavior of the existing Archive tab must stay identical | `ArchiveEngine.swift` |
| Online folders | `OnlineFolders.create/list/prepareOneDrive/cleanName`, `OnlineFolder`, `OnlinePlace` in `CloudFolders.swift` | none | `ArchiveLayout.swift` (path rules) |
| Record of each copy | `ArchivedRecord` in `ArchivedView.swift`, table `archived` in `InventoryStore.swift` | Additive optional fields only (the pattern already used for `parts`, `cloud`) | none |
| Proof before delete | `ArchiveProver.prove/confirm`, `ArchiveProof` in `ArchiveProof.swift` | none | none |
| Verified delete, confirmed twice | `ArchivedRemovalView`, `ArchiveCompletion`, `RemovalAfterArchive` in `ArchivedRemoval.swift`; `ArchivedOnPhone.places/completion` in `SmartPro.swift` | Add the "protected" filter beside every favorites filter (section 5) | `Protection.swift` |
| Bring back | `ArchiveRestore.verifiedCopy/verifiedCopies/toPhotos/everyPartToPhotos` | `toPhotos` returns the new Photos ID for single-file items too (it already does for multi-part); set capture date on the new item. Additive | `BringBack.swift` |
| Full-screen viewing | `PhotoPreview`, `PreviewLoader`, `ZoomableImage`, `LivePhotoPlayer` in `PreviewViewer.swift`; `Brand.viewer/onViewer` | none | `MemoryPlayer.swift` (slow motion over stills, plays videos) |
| Thumbnails after an item leaves the phone | `ArchiveThumbnails`, `ArchivedThumb` | none | none |
| Background work | `CheckInBackground` in `CheckInCenter.swift` (already registers one `BGAppRefreshTask` and one `BGProcessingTask`); the rest rule in `InsightModel.run` (Low Power Mode, thermal state) | `project.yml`: one more identifier in `BGTaskSchedulerPermittedIdentifiers` | `MemoryBackground.swift` |
| Event prep before a birthday | `EventPicker`, `CheckInEvent`, `CheckInRunner.planEvents` in `CheckIns.swift` / `CheckInCenter.swift` | New notification text and a deep link into Memories. Phase 2 | none |
| Pro gating | `ProFeature`, `ProGate.allows` in `ProTier.swift`; `ProStore.allows`, `ProStore.archiveAllowance`, `freeArchiveBytes` in `ProStore.swift`; `ProFeatureSheet`, `ProBadge` in `FreeUpHome.swift` | New `ProFeature` cases; new rows in `ProUpgradeView` | none |
| Tabs | `RootView.Tab` in `RootView.swift` | Add `.memories` (section 6). **MODIFIES EXISTING**: the tab bar gains a fourth tab | `MemoriesTab.swift` and screen files |
| Colors | `Brand` roles in `Brand.swift` | Add roles only if a new one is truly needed (status chips can use `safe`, `chipBack/chipText`, `muted`) | none |
| Sample data for tests | `DemoLibrary`, `LaunchFlags`, `InsightModel.show` | Add `--demo-memories` | none |

---

## 2. Data model (on-device)

### 2.1 Where it lives

A new SQLite file, **`memories.sqlite`**, beside `inventory.sqlite` in `Application Support/SmartPhotoVault/`, opened by a new `MemoryStore` written in the same style as `InventoryStore` (one connection, a recursive lock, `CREATE TABLE IF NOT EXISTS`).

Why a second file instead of new tables in `inventory.sqlite`:

- "Delete everything TidyAway knows about my children" becomes "delete one file", which is easy to prove and to test.
- `InventoryStore` keeps the whole scan as one JSON row (`snapshot`); memories need real rows and indexes for 50K items.
- A fault in the new store can never damage the archive list in `archived`, which removal depends on.

A second file inside it, logically: **face data is kept in its own table and its own file `faces.sqlite`**, so it can be excluded from backups and erased on its own (section 8).

File protection: `completeUntilFirstUserAuthentication` (the level `ScreenshotSorter.save` already uses), so background indexing can write while the phone is locked after first unlock.

Backups (ASSUMED, must be verified on a device): Application Support is included in iCloud and computer backups by default. `faces.sqlite` gets `isExcludedFromBackup = true` so face templates never leave the phone through a backup. `memories.sqlite` (names, birth dates, groupings, milestones) stays in the backup so a new phone keeps the parent's work. OPEN: owner may prefer excluding both.

### 2.2 Tables

`memories.sqlite`

| Table | Columns | Notes |
|---|---|---|
| `meta` | `key TEXT PRIMARY KEY, value TEXT` | `schema_version`, indexer version, last full pass date |
| `child` | `id TEXT PK (UUID), name TEXT, birth_date REAL, cover_item TEXT?, source TEXT ('album','picked','matched'), album_id TEXT?, sort INTEGER, created REAL` | Birth date is a date only (no time). `source` records how the child's photos are found (section 3.2) |
| `item` | `id TEXT PK (UUID), photo_id TEXT? , cloud_id TEXT?, digest TEXT?, bytes INTEGER?, taken REAL?, media INTEGER, year INTEGER, lat REAL?, lon REAL?, on_phone INTEGER, saved INTEGER, saved_checked REAL?, protected INTEGER DEFAULT 0, protected_by TEXT?` | One row per photo or video that Memories has touched. `photo_id` is the current Photos `localIdentifier` and is NULL after the item leaves the phone. `digest` is the SHA-256 the archive already records (`ArchivedRecord.digest`), filled when the item is saved. Indexes on `photo_id`, `digest`, `year` |
| `item_child` | `item_id, child_id, status TEXT ('suggested','confirmed','rejected'), score REAL?, decided REAL?` PK(item_id, child_id) | A photo can hold two children. `rejected` is kept so the same wrong match is never offered twice |
| `grp` | `id TEXT PK, kind TEXT ('event','trip','year','custom'), title TEXT, title_source TEXT ('suggested','parent'), starts REAL, ends REAL, lat REAL?, lon REAL?, status TEXT ('suggested','confirmed','skipped'), folder_name TEXT?` | A confirmed group is **frozen**: its members are stored, not recomputed. (`SmartGroup.id` is `event-<first photo time>`, which changes when photos are added or deleted, so it cannot be the stored key) |
| `grp_item` | `grp_id, item_id` PK both | |
| `milestone` | `id TEXT PK, child_id, rule TEXT?, title TEXT, date REAL?, status TEXT ('suggested','confirmed','rejected'), cover_item TEXT?, created REAL, decided REAL?, reason TEXT?` | `rule` is the heuristic that proposed it (nil when the parent made it by hand). `reason` is the plain sentence shown on the card |
| `milestone_item` | `milestone_id, item_id` PK both | |
| `best` | `child_id TEXT?, year INTEGER, item_id TEXT, status TEXT ('suggested','kept','swapped_out'), score REAL?, reason TEXT?` PK(child_id, year, item_id) | `child_id` NULL = the family's best of the year (works with no child set up) |
| `suggestion_seen` | `key TEXT PK, decided REAL, outcome TEXT` | So a skipped card stays skipped |

`faces.sqlite` (exists only after the parent turns child matching on)

| Table | Columns | Notes |
|---|---|---|
| `consent` | `id INTEGER PK CHECK(id=1), text_version INTEGER, agreed REAL` | Which wording the parent agreed to, and when |
| `template` | `id TEXT PK, child_id TEXT, age_band INTEGER, vector BLOB, source_item TEXT, kind TEXT ('enrolled','confirmed'), created REAL` | The child's reference face vectors. Several per child and per age band, because faces change fast (section 3.2) |
| `candidate` | `item_id TEXT, face_index INTEGER, child_id TEXT, distance REAL, box BLOB` PK(item_id, face_index, child_id) | Only faces that came close to an enrolled child. **Vectors of everyone else are not stored** (data minimization; the cost is a re-pass when a child is added) |
| `progress` | `photo_id TEXT PK, indexer_version INTEGER` | Which items the face pass has looked at, so it resumes |

### 2.3 Per-item location status

The outline's rule is that every memory shows where it lives at a glance. Three states, from two stored flags:

| `on_phone` | `saved` | Shown as | Meaning, exactly |
|---|---|---|---|
| 1 | 0 | **On phone** | It is in Apple Photos on this iPhone. TidyAway has no checked copy of it |
| 1 | 1 | **On phone + saved** | In Apple Photos, and a copy was made and checked on your storage |
| 0 | 1 | **Saved** | Not in Apple Photos any more. Its checked copy is on your storage. Bring back works from here |
| 0 | 0 | (row hidden; kept 30 days, then pruned) | Deleted outside TidyAway with no copy. Shown once as "No longer on this iPhone" in a group's count |

How the flags are kept honest:

- `on_phone`: one batched `PHAsset.fetchAssets(withLocalIdentifiers:)` per refresh, triggered by the existing `LibraryChangeObserver`, by app foreground, and after TidyAway's own delete or bring back.
- `saved`: true when an `ArchivedRecord` exists whose `photoID` or `digest` matches. An expression index is added on the archive list (`CREATE INDEX IF NOT EXISTS archived_photo ON archived(json_extract(payload,'$.photoID'))`, additive) so this is a lookup, not a scan of 50K JSON rows.
- **Honesty limit:** "Saved" means "a copy was made and checked on `<date>`". TidyAway does not watch the drive; if the person later deletes the file there, the status is stale until it is checked again. The detail sheet says "Checked when it was saved, `<date>`", and Bring back and Make room always re-check (they already do: `ArchiveRestore.verifiedCopy` compares the digest; `ArchiveProver.prove` re-reads). A "Check my saved copies" action is Phase 2.
- **iCloud originals:** `AssetRecord.inICloud` marks items whose full-size original is only in iCloud (Optimize iPhone Storage). They still count as "On phone" because they are in the Photos library on this iPhone; the existing file-facts line in `PreviewFacts` keeps saying where the original is. OPEN: whether to show a fourth "In iCloud" hint. Recommendation: no, keep three states; the outline's point is fewer states than iCloud.

### 2.4 Surviving delete and bring back

- When an item is saved, `item.digest` and `item.bytes` are copied from its `ArchivedRecord`.
- When the original is removed, `item.photo_id` becomes NULL and `on_phone` 0. Child, group, milestone, best and protected rows stay, because they hang off `item.id`.
- Bring back creates a new Photos item; `BringBack` writes its new `localIdentifier` into `item.photo_id` and sets `on_phone` 1. If the app is killed between the Photos change and that write, a repair pass on next open matches unlinked `saved` items to library items by capture time and size, then confirms by digest for the few candidates.
- New phone or restore from backup (ASSUMED): Photos IDs are not guaranteed to carry over. Phase 2 stores `PHCloudIdentifier` in `item.cloud_id` for iCloud Photos users and remaps on first open. Phase 1 documents the limit and re-links by digest for saved items only.

### 2.5 Migration

- No change to existing rows or files. First open of 1.1 creates `memories.sqlite` empty. `faces.sqlite` is created only on opt-in.
- `ArchivedRecord` gains optional fields with nil defaults (the same backwards-compatible pattern as `parts`): `memoryPath: String?` (the readable folder path shown in status, e.g. `Abby/2026/First steps`). Old records decode unchanged; `ArchivedRecordTests` gets a case for it.
- `schema_version` in `meta`; each later change is an additive `ALTER TABLE` guarded by the version.
- 1.0.x archive copies made before this version are **not moved** into the new layout. Destinations are write-only (`CLAUDE.md`); they keep their place and still count as Saved.
- `Grandfather` is untouched.

---

## 3. On-device ML pipeline

Everything in this section is a suggestion engine. Nothing it produces changes a photo, a folder or a flag until the parent confirms.

### 3.1 The pass (`MemoryIndexer`)

A second pass, separate from `InsightModel`, that runs only after the person has opened Memories (so people who never use it pay nothing):

| Stage | Input | Apple API | Output kept |
|---|---|---|---|
| A. Already done by 1.0.1 | 360 px thumbnail | `VNClassifyImageRequest`, `VNDetectFaceRectanglesRequest`, `VNGenerateImageFeaturePrintRequest` | `PhotoInsight` (labels, sharpness, brightness, closeFace, sameAs). Reused, not recomputed |
| B. Memory labels | 360 px thumbnail | `VNClassifyImageRequest` | A second, small allow-list of labels useful for milestones (section 3.4). Kept in `memories.sqlite`, not in `insights.jsonl` |
| C. Picture quality | 640 px | iOS 18+: `CalculateImageAestheticsScoresRequest` (overall score, and "utility" flag for receipts and the like). iOS 17: none | One number per photo; nil on iOS 17 |
| D. Faces (only if child matching is on) | 640 px, originals on the phone only (`isNetworkAccessAllowed = false`, same as `InsightReader.picture`) | `VNDetectFaceLandmarksRequest`, `VNDetectFaceCaptureQualityRequest`, then a face vector (3.2) | Candidates near an enrolled child only |

Videos: Phase 1 looks at the poster frame only (what `PHImageManager` returns for a video), so a child is matched in a video only if visible in that frame. Sampling several frames with `AVAssetImageGenerator` is Phase 2 (it is slow and iCloud-only videos are not on the phone).

### 3.2 Which child is in the photo

**Platform fact (confirmed in the research report):** apps cannot read Apple's People album. Vision finds faces but does not say whose they are.

Three ways to know a child's photos, cheapest and safest first. The `child.source` column records which one is in use, and they can be combined.

**Way 1, the parent's own album (no face data at all).** The parent points at an album they already keep ("Abby"), or hearts photos into one. `AssetRecord.albumIDs` already carries album membership (IN CODE). Accuracy is whatever the album is. No biometric question. This is the research report's "F6 phase 1".

**Way 2, the parent picks by hand.** A multi-select grid by month; tap to add to Abby. Slow but exact.

**Way 3, on-device matching after the parent picks a few photos.** This is what the outline describes.

- *Enrollment.* The parent picks at least 5 clear photos of the child (the picker is `PhotosPicker` with `photoLibrary: .shared()` so it returns Photos IDs). If a picked photo has more than one face, the parent taps the right face. Each face is cropped, aligned by its eye landmarks, and turned into a vector. Enrollment photos are referenced by ID; **no crop or picture is stored**, only the vectors.
- *The vector.* Two options, and this is a real fork:
  - **(a) Apple's general image feature print on the face crop** (`VNGenerateImageFeaturePrintRequest`). No model to ship, no license. But it is a general "looks alike" descriptor, not trained to tell people apart. ASSUMED: it will confuse siblings and be swayed by hats, lighting and background that leaks into the crop. Adequate for "more like this" inside one event; not adequate as the only signal across years.
  - **(b) A small face-embedding Core ML model bundled in the app** (MobileFaceNet-class, roughly 4 to 6 MB, 128 or 512 numbers per face). Purpose-built, far better at identity. Costs: app size, a model whose **license allows commercial use** (many popular pretrained face models are research-only; this must be checked model by model, OPEN), and it is unmistakably "face recognition" in legal terms.
  - **Recommendation:** build the pipeline so the vector source is one protocol (`FaceEmbedder`), prototype with (a) to measure on the owner's library, and plan to ship (b) if and only if legal review clears child matching. Do not ship (a) alone as "recognition"; it would be wrong too often on the photos that matter most.
- *Matching.* For each detected face with capture quality above a floor, compute the distance to the child's templates in the **age band** of the photo (age from birth date and capture date; bands of about 6 months under age 3, 12 months after). Two thresholds: under the strict one the photo becomes a **suggested** match shown first; between strict and loose it goes to a "Not sure" pile; over the loose one nothing is stored. No photo is ever placed in a child's vault without the parent's yes. Bulk yes is allowed ("These 40 are Abby") with a tap to exclude.
- *Learning.* Each confirmed photo may add a template for its age band (capped per band, best capture quality wins). Each rejection is stored in `item_child` and raises the bar for look-alikes of that face. This is how the model follows a growing child: it only stretches forward in time through photos the parent has confirmed.

**Honest accuracy and failure modes (ASSUMED until measured on real libraries):**

- Babies under about 12 months look alike and change weekly. Expect many "Not sure" results and few confident ones. The app should say so: "Baby photos are hard to tell apart. Add them by tapping."
- Siblings close in age, and the same child a year apart, are the classic errors. Apple's own People album gets these wrong (forum reports in the research).
- Face models are trained mostly on adults; error rates on young children are higher. No published number should be quoted to users.
- Side views, sunglasses, masks, costumes, face paint, motion blur, small faces in group shots: missed. A missed photo is the common failure, and it is the safer one.
- A wrong match is worse than a missed one. Thresholds are set for few wrong matches at the cost of more misses, and are calibrated on the owner's library on his iPhone, nothing uploaded (the rule already in `CLAUDE.md`).
- A debug-only screen reports precision and recall against the parent's confirmations so thresholds are tuned on evidence.

### 3.3 Events and trips

Reused unchanged: `SmartGrouper.segments` (time gaps, a jump of 30 km, or 6 hours) and `SmartGrouper.trips` (80 km from where photos are taken on the most days, including a night away), named by `Recognition.moment` ("Birthday party", "Beach trip", "Christmas").

What is new:

- **Freezing.** When the parent accepts a suggested event, its members and title are written to `grp` / `grp_item` and never recomputed. Photos taken later in the same time window are offered as "Add 6 new photos to this event?".
- **Smaller events.** `SmartGrouper.eventMinimum` is 20 because the Archive tab wants groups worth copying. Memories uses its own lower floor (ASSUMED 8) through a parameter; the Archive tab's value does not change.
- **Naming.** Suggested title = moment name if `Recognition.moment` finds one, otherwise the date ("Saturday, March 14"). With a child and a birthday within 3 days of the event and a `birthday_cake` label: "Abby's 3rd birthday". The parent can rename; `title_source` records who named it.
- **Place names are not in Phase 1.** Locations are stored rounded to about 1 km (IN CODE) and the privacy text says photo locations stay on the iPhone. Turning coordinates into "Lake Tahoe" means sending them to Apple's geocoder. OPEN for the owner; Phase 2 at the earliest, opt-in, with the privacy text updated.
- **Limits:** photos with no location (screenshots are already excluded; AirDropped and messaged photos often lack it) cluster by time only; a multi-day event at home splits by night; two families' events on one day merge.

### 3.4 Milestone candidates

A milestone suggestion is `rule + child + evidence photos + a plain reason`. Rules are a small table in code (`MilestoneRules`), each a pure function that is unit-tested with made-up records, the way `CleanupGrouper` is tested.

| Rule | Age window | Evidence it looks for | Suggested title (the parent can change it) |
|---|---|---|---|
| Birth and first days | 0 to 14 days | Any confirmed photos of the child | "Abby's first days" |
| First birthday, each birthday | Birthday ± 3 days | An event near the date; `birthday_cake` label raises confidence | "Abby's 1st birthday" |
| First steps | 9 to 18 months | **Videos** of the child, 5 to 60 s, several in a few days | "Maybe Abby's first steps?" |
| First words | 10 to 24 months | Short videos with a close face | "Maybe one of Abby's first words?" |
| First day of school | Ages 3 to 6, late Aug to mid Sep (or local term dates, OPEN) | Morning photos on a weekday, child alone, outdoors | "First day of school?" |
| First holiday of each kind | Any | First event with `christmas_tree`, `snow`, `beach` labels for this child | "Abby's first Christmas", "first time at the beach" |
| First trip | Any | First `SmartGrouper` trip with confirmed photos of the child | "Abby's first trip" |
| Graduation, first bike, first swim | By label | `graduation`, bicycle and pool labels if the iPhone's label list has them | By label |
| Same day each year | Any | Photos of the child on the same calendar date across years | "Abby on March 14, year by year" |

Rules that must hold:

- **Honest wording.** Anything inferred from age and a video is phrased as a question ("Maybe...?"). TidyAway cannot hear a first word or see a first step; it can only notice that a video of the right kind exists at the right age. The card shows its reason: "A 14-second video from when Abby was 11 months old."
- **Never auto-labeled.** A milestone is `suggested` until the parent taps Keep (optionally renaming and choosing the date and cover). `rejected` is remembered per rule and child so it is not offered again.
- **The parent can add any milestone by hand** ("Lost first tooth") with photos they choose. Hand-made milestones have no rule.
- **Labels are verified, not assumed.** `Recognition.swift` notes that every label it uses is checked against the iPhone's own list by a test (`RecognitionTests`). The extra milestone labels above (bicycle, pool, school and so on) are candidates only until that same test passes for them; any that do not exist are dropped from the table.
- **Requires a birth date and a known set of the child's photos** (any of the three ways in 3.2). Without a child, only the label-based family events appear.

### 3.5 Best-shot selection ("the best of 2026")

Two levels, both reused where possible:

1. **Within a look-alike set:** unchanged. `SmartGrouper.best` (favorite, then edited, then sharpest) and, where faces are present, `BestShot.pick` (everyone's eyes open, clearest faces, sharpest), with the reason string it already produces.
2. **Across a year** (`BestOf.pick`, new, pure function):
   - Always in: the person's favorites, edited photos, covers of confirmed milestones.
   - Score for the rest: aesthetics score (iOS 18+) or sharpness and brightness (iOS 17), plus face capture quality, plus a bonus for confirmed child photos, a bonus for videos of 5 to 60 s, minus look-alike extras, minus "utility" pictures.
   - Spread: a quota per month and per confirmed event, so December does not take the whole list and every event is represented.
   - Size: about 60 per child per year by default (ASSUMED; the research suggests about 100 per family year). The parent swipes Keep / Swap; alternates from the same look-alike set are one tap away.
   - Every pick shows why: "your favorite", "everyone's eyes open", "sharpest of 6".

Honest limits: Apple's aesthetics score rewards technically good pictures. A blurry first step can matter more than a sharp sunset. That is why favorites and milestone covers are forced in, why the result is a suggestion the parent edits, and why nothing is cleared on the strength of a score.

---

## 4. Archive on demand, folder layout, bring back, status

### 4.1 Folder layout on the person's storage

```
TidyAway/
  Abby/
    2026/
      First steps/
        IMG_4812.MOV
        IMG_4813.HEIC
      Abby's 3rd birthday/
      IMG_5001.HEIC            (Abby's 2026 photos that are in no event)
  Family/                      (photos with no confirmed child, or with two children: see below)
    2026/
      Beach trip/
```

Rules (`ArchiveLayout`, a pure function from an item's confirmed child, year and group to a path; unit-tested):

- **Year** = the capture year in the phone's calendar and time zone. Items with no capture date go to `Undated/`.
- **Event folder** = the confirmed group's title, passed through `OnlineFolders.cleanName` (IN CODE: trims and removes characters the services refuse). Two events with the same title in one year get the date added: `Beach day (Jul 12)`. Suggested-but-unconfirmed events do not make folders; their photos go to the year folder.
- **Child folder** = the child's name through the same cleaner. Renaming a child later does **not** rename folders on the storage (write-only rule); new saves use the new name and the old folder stays. The rename sheet says so.
- **A photo with two confirmed children** is copied **once**, to `Family/<Year>/<Event>/`, and shows as Saved on both children's pages. It is never copied twice. OPEN: the owner may prefer "the first child's folder".
- **Root per destination** (IN CODE, unchanged): OneDrive `My files › TidyAway`, Dropbox `Apps › TidyAway`, Google Drive `TidyAway Archive` (the name the `drive.file` scope folder already has; it is not renamed). For a drive, a server or any Files folder, a `TidyAway` folder is made inside the folder the person picked, unless that folder is already called TidyAway.
- **File names** are the originals (`VerifiedArchive.primary`). A name already present in the target folder is the existing `ArchiveError.conflict` (the item stays on the phone and is listed); sub-folders make this much rarer than in today's single folder.
- **Already saved items are skipped**, wherever their copy is. An item with an `ArchivedRecord` at the chosen destination is shown as "Already saved" and not copied again, so re-running "Save Abby's 2026" is cheap and makes no duplicates.
- Readable anywhere: plain folders and original files, nothing proprietary. A per-year index file for people browsing on a computer is Phase 2.

### 4.2 How it builds on the verified copy (`ArchiveEngine`)

The engine is the three loops lifted out of `PhotoArchiveView` with one change: **each item carries its own target folder.**

| Destination | Today (IN CODE) | With per-item folders |
|---|---|---|
| Files folder, drive, server | `VerifiedArchive.copyEvery(item, to: destination, wifi:, flush: false)`, one `flushDrive` at the end, `ArchivedRecord.folderBookmark` = bookmark of the destination | Create the sub-folders under the security-scoped destination, copy to the sub-folder, same single flush. Record a bookmark of the **sub-folder** so `ArchiveProver.folder(of:)` and `ArchiveRestore.verifiedCopy` work unchanged. ASSUMED: a bookmark of a child folder resolves later on USB drives and SMB servers the way the parent's does; **must be proven on a device** before anything else is built on it. Fallback: bookmark the parent and add a `subpath` field that the prover and restore append (touches proof code, so it needs its own tests). **APPROVED CHANGE (owner, 2026-12-01: "Picked folder plus path"):** the fallback is the design. Records keep the bookmark of the folder the person picked and add the relative path inside it; the prover and restore append it. No sub-folder bookmarks, no Part B device test |
| Google Drive | `GoogleDriveClient.streamUploadEvery(item, folderID:, token:)` | Resolve or create each folder level once per run with `OnlineFolders.create` (it reuses an existing folder of that name), cache path → folder ID, upload into it |
| OneDrive, Dropbox | `CloudArchive.uploadEvery(item, to:, token:, folder:)`, `OnlineFolders.prepareOneDrive` | Pass an `OnlineFolder` whose `path` is `Abby/2026/First steps`. Both services address by path already |

Everything else is exactly the shipped behavior and is not re-specified: streaming fingerprint, size check to the byte, records saved as each item finishes, the 5 GB allowance check (`ProStore.archiveAllowance`), the FAT32 4 GB check, Wi-Fi check for a home server, the run screen (`ArchiveProgressView`, `ArchiveRun`), the activity log lines without file names.

**Regression guard:** after the extraction, the Archive tab must behave identically. `ArchiveLiveTests`, `ArchivePartsIntegrationTests`, `CloudArchiveTests`, `DriveStreamUploadTests`, `SavedDriveTests` and `testEveryArchiveDestinationIsStillOffered` must pass unchanged, and the owner's `PHONE_TEST_CHECKLIST.md` is re-run with a drive and each cloud.

Alternative considered and not recommended: hand the items to the Archive tab through `ArchiveBasket.shared.send` and let the person finish there. It needs no extraction, but it drops the person out of the child's page into a different tab with a flat folder, which defeats "one tap" and the readable layout.

### 4.3 The Save flow

1. On a child's year, an event, a milestone or a whole year: **Save to my drive**.
2. A sheet shows: what (312 photos, 41 videos, 6.2 GB; 38 already saved and skipped), where (the destination last used, with Change), the folder it will make (`TidyAway › Abby › 2026`), free-plan allowance if relevant, and the existing copy sign-off (unchecked, wording from `ACTION_AUTHORIZATION.md`, not reworded).
3. Copy runs on the existing progress screen. The app must stay open (as today; `isIdleTimerDisabled` is set during a run). Copying is **not** moved to the background in this version.
4. Result: "312 saved and checked", any that could not be copied listed with the existing reasons, and, if `RemovalAfterArchive.enabled`, the existing offer to make room.

If no destination was ever chosen, step 2 opens the existing destination screen (all seven destinations, unchanged).

"One tap" in the outline means one tap to start from wherever the person is. The sign-off tick and the Copy button stay, because `CLAUDE.md` requires a sign-off before any copy, removal or restore. OPEN: whether a returning person who already agreed for this destination may skip the tick. That is a change to authorization wording and belongs to the owner and counsel.

### 4.4 Bring back

1. On any item, event, year or child-year whose status is **Saved**: **Bring back**. (Hidden for "On phone + saved": the original is still here, and bringing it back would make a duplicate.)
2. Sheet: count and size, free space on the phone (refuses, kindly, if it will not fit), where from, the existing put-back sign-off.
3. For each item: `ArchiveRestore.toPhotos` (downloads or reads the copy, checks it against the recorded fingerprint, adds it to Apple Photos; Live Photos and edited photos come back whole through `everyPartToPhotos`).
4. New in this version: the new item's capture date is set from `item.taken` on the creation request (ASSUMED needed for some videos; verify on a device whether Photos already reads it from the file), the new Photos ID is linked to the memory item (2.4), and the item rejoins its child, event, milestones and protected state.
5. Result screen: "41 back on your iPhone, full quality." Failures listed with the existing messages (`ArchiveRestoreError.folderGone`, Wi-Fi, sign-in).

Limits to state plainly: bringing back needs the drive plugged in, the server reachable on Wi-Fi, or the cloud signed in. Favorites, albums and captions set in Photos before the item left are not restored (they were never in the file); TidyAway re-applies only its own groupings. Full quality means the exact original bytes, proven by the fingerprint.

### 4.5 Status indicators

- **Per item:** a small corner mark on every thumbnail. On phone: none (the calm default). On phone + saved: a small green check (`Brand.safe`). Saved only: the thumbnail from `ArchiveThumbnails` slightly dimmed with a small drive mark. Each has an accessibility label in words; color is never the only signal.
- **Per group** (event, year, child-year): one line, always present: "312 on your iPhone · 120 saved to your drive · 38 only on your drive".
- **Detail sheet** (extends `PreviewInfoSheet`, which already shows whether a checked copy exists): where the copy is (`Google Drive › TidyAway Archive › Abby › 2026`), when it was checked.
- Words used: "on your iPhone", "saved to your drive", "bring back". Never "library", "sync", "optimize", "cloud-only".

---

## 5. Free up space integration

### 5.1 Protected best

`protected = 1` on an item when the parent keeps it in a Best of the year, makes it a milestone cover, or taps Protect. It is TidyAway's own flag; it does **not** touch the Favorite heart in Apple Photos.

One rule in one place: `Protection.contains(_ photoID:)`, read from an in-memory set loaded at launch. It is applied **beside every favorites check that exists today** (fix globally, not locally). The sites, from a search of 1.0.1:

| Where (IN CODE) | Today | Add |
|---|---|---|
| `CleanupGrouper.groups` in `FreeUpGroups.swift` (`candidates`) | drops favorites and edited | drops protected |
| `CleanupGrouper.keepSets` / `SmartGrouper.best` | favorite, then edited, then sharpest stays | protected stays first; a protected photo is never an "extra" |
| `SmartGrouper.score`, `topics`, `darkShots`, `videoGroups`, `largeVideos`, `oldVideos` | `!favorite` | and not protected (a protected item may still be **copied**, never suggested to leave) |
| `ArchiveFilters.swift` line 24 | `!record.favorite` | same |
| `CleanupListView` in `CleanupViews.swift` (`selectable`, toggle guard, lock label) | favorites cannot be ticked | protected cannot be ticked; lock label "In Abby's best, kept" |
| `DuplicateRemovalPlan` in `DuplicateRemoval.swift` | never removes a favorite | never removes a protected copy; the protected copy is the one kept |
| `TidyTotals` in `FreeUpHome.swift` | excludes favorites from the totals | excludes protected, so the headline number never counts them |
| `ArchivedOnPhone.load` in `SmartPro.swift`, `ArchiveCompletion.removable` in `ArchivedRemoval.swift` | `!asset.isFavorite` | and not protected |
| `DashboardModel.delete` in `PhotoInventory.swift` ("the one place that asks Photos to delete") | re-checks favorites at the last moment | re-checks protected at the last moment and refuses the batch if one slipped in. This is the backstop |
| `PhotoPreview` in `PreviewViewer.swift` | "Favorite, kept" | "Protected, kept" |
| Check-in tallies (`CheckInRunner.tally`) | built from the same groups | inherits the filter |

A guard test, in the spirit of `testEveryArchiveDestinationIsStillOffered`: `testProtectedPhotosAreNeverOfferedAnywhere` builds a snapshot where every photo is protected and asserts that every group, category, duplicate plan and removable list is empty.

**Honesty limit:** TidyAway cannot stop someone deleting a photo in Apple's Photos app. "Protected" means TidyAway will never suggest or perform its removal. The (i) text says exactly that. OPEN: offer to also add protected photos to an album in Apple Photos ("Abby's best") so they are easy to find there; that writes to the person's library and needs its own yes.

**Unprotecting** is always possible, one item at a time, from the item or from the Best-of screen. It never happens in bulk as a side effect of something else.

### 5.2 Make room

A **Make room** button on the Memories home and on each child-year. It lists what is **On phone + saved** and **not protected**, largest first, with the freed size, and hands that list to the shipped flow:

`ArchivedOnPhone.places` → `ArchivedOnPhone.completion(for:)` → `ArchivedRemovalView`.

That flow is unchanged and is where "confirmed twice" already lives: every copy proven again (`ArchiveProver.prove`), one copy actually brought back and compared as a test, the unchecked sign-off, the final `ArchiveProver.confirm` at the moment of deleting, then Apple's own confirmation, then the Recently Deleted explanation. Nothing is pre-selected. "Freed" is not said until the space is back (existing rule).

The line under the button always says what stays: "Abby's 212 protected photos stay on your iPhone."

### 5.3 Before a birthday or holiday (Pro, Phase 2)

`EventPicker` already finds birthdays and big events in the next 14 days and plans one notification before each (IN CODE). New: when the event's date matches a child's birthday (from the birth date, no calendar needed) or a confirmed event from a previous year, the notification reads "Abby's birthday is Saturday. Make room, and bring back last year's best?" and opens a screen with the two actions. Calendar titles are still used only in the notification text and never stored (existing privacy promise).

---

## 6. Screens and navigation

### 6.1 Where it goes: a fourth tab

Today: **Free up** (launch tab), **Archive**, **More** (`RootView.Tab`, IN CODE).

**Recommendation: add one tab, "Memories", second in the bar: Free up · Memories · Archive · More.** Free up stays the launch tab and nothing on the other three tabs moves.

Why this is the simplest option:

- The four pillars need one home that is one tap from anywhere. Inside Archive, Memories would sit behind the Move out / Get back switch (two modes already share that tab); inside More it would be hidden; as a card on Free up it would compete with the app's single headline action.
- Four tabs is still within the iPhone's comfortable range, and each keeps one job: clear junk / enjoy and keep / move things in bulk / everything else.
- Archive keeps its power-user role (groups, filters, any destination, Files picks). Memories calls the same engine with fewer choices.

MODIFIES EXISTING: the tab bar changes for every user, so it needs the owner's explicit yes, a line in the release notes, an update to `CrawlerUITests` and `StoreScreenshotsUITests`, and the welcome story (`WelcomeStory.swift`) may want one new panel (OPEN).

Alternatives, not recommended: replace Archive with Memories and move bulk archiving inside it (removes a shipped tab; against the hard rule); a card on Free up that opens Memories full screen (cheapest, but two taps deeper and easy to miss).

### 6.2 Every screen

Identifiers in brackets are the suggested `accessibilityIdentifier` roots for UI tests.

| # | Screen | Purpose | States |
|---|---|---|---|
| M0 | **Memories home** [memories-home] | One calm page: children (cards with age), This year, Years, Events & trips, a Suggestions strip, Make room | No Photos access (reuses the existing Settings prompt) · No check yet (reuses `ArchiveScanCard`) · First time (a short "Set up" card: add a child or just browse by year) · Ready · Getting to know your photos (progress, "resting while the iPhone is warm / in Low Power Mode") · Limited access note |
| M1 | **Add a child** [child-add] | Name, birth date, then how to find their photos: "Use an album", "I'll pick them", "Find them for me" | Name and date entry · Album picker · Manual grid · Pro sheet when adding a second child on Free |
| M2 | **Find them for me: consent** [child-consent] | The opt-in for on-device face matching: what it does, where the data stays, how to erase it. Unchecked acknowledgment, disabled button | Off by default · Agreed · Hidden entirely when `ChildMatching.enabled` is false |
| M3 | **Pick clear photos** [child-enroll] | Choose 5 or more clear photos; tap the right face when there are several | Fewer than 5 · Face not clear enough (asks for another) · Ready |
| M4 | **Is this Abby?** [child-review] | Batches of suggested matches as a grid; Yes to all, tap to exclude, No | Sure pile · Not sure pile · All caught up · Still looking (progress) |
| M5 | **Child page (the Vault)** [vault] | Header photo, "Abby, 2 years 3 months", milestones row, one section per year with its best, status line, Play, Save, Bring back | No photos yet · Suggestions waiting · Ready · Year saved / partly saved |
| M6 | **Year** [memory-year] | A child's year, or the family's year: events, best of, everything, status line, Save / Bring back / Make room | Empty · Mixed status · All saved · All on phone |
| M7 | **Event or trip** [memory-event] | The photos of one event, rename, cover, Save / Bring back | Suggested (Keep / Rename / Skip) · Confirmed · New photos to add |
| M8 | **Suggestions** [memory-suggestions] | All cards in one list: events to keep, milestones to confirm, best-of ready to review. Accept / Rename / Skip, each with its reason | Cards · Nothing to review |
| M9 | **Milestone** [milestone] | Title, date, age at the time, cover, photos and videos; edit; add by hand | Suggested (question wording) · Confirmed · Hand-made · Rejected (not shown again) |
| M10 | **Best of the year review** [best-review] | Swipe through the suggested best: Keep / Swap, alternates one tap away, reason on each | Reviewing · Done (count protected) · iOS 17 note is not shown to users; the score simply uses fewer signals |
| M11 | **Immersive viewer** [memory-player] | Full screen, black (`Brand.viewer`), slow gentle motion on stills, videos play, swipe through; "Play Abby's 2026" | Paused · Playing · Item is Saved only (shows its kept thumbnail and a Bring back button) · Reduce Motion on (cross-fades only) |
| M12 | **Save sheet** [memory-save] | 4.3 | Needs a destination · Ready · Over the free 5 GB (Pro sheet) · Does not fit · Running (existing progress view) · Result |
| M13 | **Bring back sheet** [memory-bring-back] | 4.4 | Ready · Not enough room on the iPhone · Drive not connected / not on Wi-Fi / signed out · Running · Result |
| M14 | **Make room** [memory-make-room] | 5.2; ends in the existing removal screen | Nothing saved yet (offers Save first) · List · Existing removal states |
| M15 | **Children & privacy** [memory-settings] (also reachable from More › Help & privacy) | Edit a child, turn matching off, **Erase face data**, **Erase all Memories data**, plain explanation of what is stored | Matching on / off · Confirm erase (a TidyAway-styled sheet, not a system alert) |

Two-tap rule check: home → child → year; home → Years → 2024; home → Events → an event; home → child → a milestone. All two taps.

Design constraints carried from the outline and `CLAUDE.md`: one idea per screen, headlines are actions, extra detail behind (i), `Brand` roles only (no color literals), SF fonts, Dynamic Type to the largest sizes, dark mode, VoiceOver labels on every status mark, never red, portrait on iPhone.

---

## 7. Free vs Pro

Proposal for the owner to decide (the outline's proposal, made concrete against `ProTier.swift`). Principle kept from the vision: charge for labor saved, never for the exit. So **bringing back, making room and looking at your own memories are never behind Pro.**

| Capability | Free | Pro | Gate |
|---|---|---|---|
| Years, Events & trips, suggestions, renaming | Yes | Yes | none |
| Vault for one child (any of the three ways to find photos), age timeline | Yes | Yes | none |
| More than one child | No | Yes | new `ProFeature.moreChildren` |
| Milestones | Suggested and hand-made, for the free child | For every child | follows `moreChildren` (no separate count limit; see open question 7) |
| Best of the year | Current year | Every year, and the yearly prompt | new `ProFeature.bestOfEveryYear` |
| Viewer: full screen, swipe, videos | Yes | Yes | none |
| "Play the year" with motion and music | No | Yes | new `ProFeature.playTheYear` |
| Save to my drive | First 5 GB in total (shared with the Archive tab) | Unlimited | existing `ProFeature.unlimitedArchive` and `ProStore.archiveAllowance`, unchanged |
| Bring back | Yes | Yes | none |
| Make room (verified delete) | Yes | Yes | none |
| Reminder before a birthday or holiday | No | Yes | existing `ProFeature.extraCheckIns` |

Implementation notes:

- `ProGate.allows(_:pro:grandfathered:)` stays the one rule. The new cases follow the default branch (Pro only). `Grandfather` continues to cover `smartPicks` only. `ProPlanTests` gets one case per new feature.
- Locked rows use the existing `ProBadge` and `ProFeatureSheet` half sheet; `ProUpgradeView` gains the new lines. Quiet prompts only, as today.
- Going from Pro back to Free never hides or deletes anything already made: extra children become view-only (browse, bring back, make room still work; adding to them is locked).
- `TesterAccess` and the `--pro` launch flag work unchanged.

---

## 8. Privacy and legal

**This section is engineering input for counsel. It is not legal advice.**

### 8.1 What changes in what the app does

| Today (`PRIVACY.md`, IN CODE) | With this version |
|---|---|
| "does not identify people" | With child matching on, the app decides whether a face is probably a child the parent enrolled |
| Face scores "used on screen and not saved" | Face vectors of enrolled children are saved on the iPhone |
| "It never keeps a picture" | Still true: no picture and no face crop is stored, only numbers and Photos IDs. (Thumbnails of archived items are already kept by `ArchiveThumbnails`, disclosed today) |
| No names or birth dates | A child's first name and birth date, typed by the parent, kept on the iPhone |
| Folder names are the person's choice | Folders on the person's own storage carry the child's name and event titles |

### 8.2 Engineering commitments

1. **Off by default, opt-in per feature.** Child matching needs the explicit consent screen (M2). Albums and hand-picking need no face data at all and work without it.
2. **On the iPhone only.** No network call anywhere in the pipeline; `isNetworkAccessAllowed = false` for every image the indexer reads; no analytics (there are none today). A unit test asserts that the Memories modules import no networking type.
3. **Not in backups.** `faces.sqlite` is excluded from iCloud and computer backups (2.1). To be verified on a device.
4. **Minimal.** Vectors are stored only for enrolled children's templates and near matches, not for every face in the library. No vector for adults, friends or strangers is kept.
5. **Erasable.** "Erase face data" deletes `faces.sqlite` and its sidecar files at once and returns matched-only children to "pick by hand" (confirmed photos stay in the vault, because the parent confirmed them; the vectors do not). "Erase all Memories data" deletes both files. Deleting the app deletes everything. Deleting a child deletes that child's templates and candidates in the same transaction.
6. **Not logged.** The Activity log keeps its rule: counts and outcomes, no file names. Child names, milestone titles and event titles are never written to it.
7. **Not sent to the developer, ever,** including in "Contact us" diagnostics.
8. **A kill switch.** `ChildMatching.enabled` (a compile-time constant, like `RemovalAfterArchive.enabled`) hides M2 to M4 completely. The version can ship with it off.

### 8.3 OPEN: legal review needed before child matching ships

Questions for counsel, with the facts above:

- **US state biometric laws.** Illinois BIPA, Texas CUBI, Washington's biometric and consumer health data laws, and newer state privacy laws that treat face templates and children's data as sensitive. The central question: does an app that computes and stores a face template **only on the user's own device, never received by the developer**, "collect", "capture" or "possess" a biometric identifier under each statute? If any does, what written notice, consent, retention schedule and destruction policy are required, and can a parent consent for a child? BIPA carries a private right of action with statutory damages, so this is the highest-stakes item.
- **COPPA.** The user is the parent, not the child, and nothing is sent to the operator. Counsel to confirm the rule does not apply, taking into account that the current rule lists biometric identifiers as personal information, and that the app must not be presented as directed to children.
- **Outside the US.** If the app is sold in the EU or UK: face templates used to tell people apart are special-category data under GDPR. Whether the developer is a controller at all when the data never leaves the device, and whether a DPIA is advisable. Simplest mitigation if the answer is unclear: ship child matching in the US only at first, or leave it off outside the US (OPEN, owner).
- **Apple's terms.** The App Review Guidelines and the developer license have face-data terms written around the camera's depth and face-tracking APIs. Counsel or the owner to confirm whether they reach Vision face analysis on library photos, and that the feature description for App Review is accurate.
- **Model license.** Any bundled face model must be licensed for commercial use, including its training data terms (3.2).
- **Wording.** The consent text on M2, the changes to `PRIVACY.md`, and whether the copy and put-back sign-offs in `ACTION_AUTHORIZATION.md` need a new disclosure version for saving into named child folders. `CLAUDE.md` already lists counsel review of that file as an owner to-do.

**Recommendation:** build and ship Phase 1 with `ChildMatching.enabled = false` (children by album and by hand), and turn matching on in a later build only after counsel answers the first question in writing. The vault, milestones, best-of, saving, bringing back and making room all work without it.

### 8.4 App Store privacy label and manifest

- **Privacy label (ASSUMED from Apple's definition that "collect" means data sent off the device to the developer or partners):** stays "Data Not Collected". `NSPrivacyCollectedDataTypes` in `Sources/PrivacyInfo.xcprivacy` stays empty. Owner to confirm when answering the App Store Connect questions.
- **Required-reason APIs:** no new category expected (file timestamps, disk space and UserDefaults are already declared). Re-check after the build.
- **Permission strings (`project.yml`):** `NSPhotoLibraryUsageDescription` should add that the app can group photos by child and event on the iPhone. No new permission is required. The calendar string is unchanged.
- **`PRIVACY.md`, the in-app `PrivacyView` (`MoreTab.swift`) and the Help FAQ** need new paragraphs; `testHelpAndPrivacyKeepEveryParagraph` guards that none is lost.
- **Store listing and marketing:** any line that says TidyAway "does not identify people" must change in the same release. Do not advertise recognition accuracy.

---

## 9. Performance budget for a 50K-photo library

All timings are **ASSUMED** targets to be measured on the owner's iPhone and on the oldest supported device before the mockup's promises are final.

| Work | Budget | How |
|---|---|---|
| Memories home opens | Under 300 ms to first content | Reads counts and covers from `memories.sqlite` with indexes; never decodes the scan JSON on the main thread (it is already in memory in `DashboardModel.snapshot`) |
| Scroll any grid | 60 fps, memory under about 150 MB | `LazyVGrid`, the existing `AssetThumbnail` cache, thumbnail requests cancelled off screen. Viewer keeps the existing window of items (`PreviewWindow`) |
| Events and trips for 50K items | Under 2 s, off the main thread | `SmartGrouper.segments` is one sort and one pass (IN CODE); run in a detached task and cache the result per scan date |
| Status refresh for 50K items | Under 1 s | One batched Photos fetch plus one indexed query; incremental after that from `LibraryChangeObserver` |
| Memory labels and quality pass | About 50 to 100 ms per photo; 50K in roughly 45 to 90 minutes of running time, spread over days | 24 per batch as in `InsightModel.run`, `autoreleasepool` per item, newest year first so the page fills where the parent is looking |
| Face pass (if on) | About 80 to 150 ms per photo that has a face; skips photos where 1.0.1 found no face at all | Runs only on photos near the enrolled child's lifetime (from the birth date onward), which removes most of a long library |
| Adding a second child later | A re-pass of the face stage only for that child's lifetime | Because vectors of unmatched faces are not kept (8.2). The parent sees "Looking for Ben in your photos" with progress |
| Storage on the phone | `memories.sqlite` under 30 MB at 50K items; `faces.sqlite` under 5 MB (templates and near matches only; 128 numbers as 16-bit values is 256 bytes each) | |
| App size | Plus 4 to 6 MB if a face model is bundled; zero otherwise | |
| Battery | No measurable drain on battery in the background; foreground work pauses in Low Power Mode and when warm | See below |

### Background processing plan

- **While the app is open:** the indexer runs like `InsightModel` does today, at utility priority, and **rests** when `isLowPowerModeEnabled` or the thermal state is serious or critical (same rule, IN CODE), and additionally when the battery is under 20% and not charging.
- **While the app is closed:** one new `BGProcessingTask`, `com.bienyam.SmartPhotoVault.memories.index`, registered beside the two check-in tasks (`CheckInBackground.register`) and added to `BGTaskSchedulerPermittedIdentifiers` in `project.yml`. `requiresExternalPower = true`, `requiresNetworkConnectivity = false`. In practice iOS runs it overnight on the charger.
- **Checkpointing:** progress is written after every batch (the pattern `InsightStore.append` uses), so the task's expiration handler only has to set a flag; work resumes exactly where it stopped. The task re-submits itself while work remains.
- **Honest expectation:** iOS decides if and when a background task runs. Some phones will never run it. The design assumes foreground progress is the baseline and background is a bonus; the home screen always shows how far along it is and never blocks on it.
- **Never in the background:** copying, deleting, bringing back, or anything that needs a decision. The privacy text already promises "Nothing is deleted in the background".
- **iCloud-only originals:** the indexer never downloads. It uses the thumbnail Photos already has; where even that is too small for a face, the item is left for the parent to add by hand.

---

## 10. Risks, open questions, phases, effort, tests

### 10.1 Risks

| # | Risk | Likelihood | Impact | Mitigation |
|---|---|---|---|---|
| R1 | Legal exposure from child face templates | Unknown until counsel answers | High | Ship with matching off; albums and hand-picking first; section 8 commitments |
| R2 | Extracting the copy loops breaks the shipped Archive tab | Medium | High (verified copy is the product's core promise) | Extract with no behavior change in its own PR, existing tests unchanged, device checklist re-run, before any Memories screen uses it |
| R3 | Sub-folder bookmarks do not resolve on some drives or servers | Medium | High (Bring back and proof depend on it) | Device test first (USB-C drive, SMB server, iCloud Drive); fallback design in 4.2 |
| R4 | Wrong child match or wrong milestone shown to a parent | High without care | Medium to high (trust) | Everything is a suggestion with a reason; strict thresholds; question wording; rejections remembered |
| R5 | A precious photo is cleared | Low | Very high | Protection applied at every favorites site plus the last-moment backstop; nothing pre-selected; verified delete unchanged |
| R6 | "Saved" status is stale because the person changed their drive | Medium | Medium | Status wording carries the date; every bring back and removal re-checks; Phase 2 "Check my saved copies" |
| R7 | Identity lost on delete and bring back, or on a new phone | Medium | Medium | Own item IDs plus digest (2.4); repair pass; cloud identifiers in Phase 2 |
| R8 | Indexing is slow or warms the phone on 50K libraries | Medium | Medium | Opt-in pass, newest first, rest rules, charger-only background task; measure before promising |
| R9 | Scope: four pillars in one version | High | Schedule | Phasing below; matching, music, event prep and place names are out of the first build |
| R10 | Fourth tab confuses existing users | Low | Low | Free up stays the launch tab; nothing moves; release note |
| R11 | Aesthetic score picks pretty over meaningful | High | Low to medium | Favorites and milestone covers forced in; parent reviews; alternates one tap away |
| R12 | Bundled music or model licensing | Medium | Medium | Both deferred; license checked before any asset is added |
| R13 | App Review questions about face analysis of children | Medium | Schedule | Accurate review notes; feature off by default; matching can stay off for the first submission |

### 10.2 Open questions for the owner

1. **Child matching in the first build?** ★ Recommended: build Phase 1 with children found by album and by hand, ship matching later, off until counsel clears it. Why: every other part of the vault works without it and it removes the only legal blocker from the release.
2. **A fourth tab "Memories", second in the bar?** ★ Recommended yes. This changes the tab bar for everyone, so it needs your explicit yes.
3. **Photos with two of your children:** save once under `Family/` (★ recommended, no duplicates) or under the first child's folder?
4. **Event folder names:** plain title as in the outline (`First steps`), or date first (`2026-03-14 First steps`) so folders sort by date on a computer? ★ Recommended: plain title, with the date added only when two titles collide; revisit after you see real folders.
5. **Sign-off on Save and Bring back:** keep the tick every time (★ recommended, it is the current rule), or let a returning person skip it for a destination they have already approved? The second needs counsel on `ACTION_AUTHORIZATION.md`.
6. **Protected photos and Apple Photos:** keep protection inside TidyAway only (★ recommended for the first build), or also add them to an album in Photos?
7. **Free plan limits:** is "one child, the current year's best, 5 GB of saving, no Play the year" right? Should free milestones be unlimited for that one child (★ recommended yes: a cap on memories would feel like charging for the exit)?
8. **Minimum iOS:** stay on iOS 17 with a simpler quality score there (★ recommended, older phones are the ones short on space), or move to iOS 18?
9. **Backups:** face data is never backed up. Should names, birth dates, events and milestones be in the phone's backup so a new iPhone keeps them (★ recommended yes)?
10. **Place names for events** ("Lake Tahoe"): they need rounded photo locations to be sent to Apple's geocoder, which the current privacy text rules out. Leave out (★ recommended for now) or add as an opt-in later?
11. **Music in "Play the year":** needs licensed tracks bundled in the app. Defer to a later build (★ recommended) or source tracks now?
12. **Countries:** if matching ships, US only at first?
13. **Best-of size:** about 60 per child per year as the default?
14. **Welcome story:** add one Memories panel, or leave the welcome as it is?
15. **1.0.x archive copies:** leave them where they are (★ recommended; destinations are write-only) and only show them as Saved, or offer a guided "save again into the new folders" that uses more space?

### 10.3 Phased plan and rough effort

Effort is in weeks for one developer (or one coding agent with review), **ASSUMED**, excluding the owner's device testing and App Review. S = up to 1 week, M = 1 to 3 weeks, L = 3 weeks or more.

**Phase 0: foundations (no user-visible change). About 3 to 4 weeks.**

| Item | Effort |
|---|---|
| 0.1 Device spike: sub-folder copy, bookmark, proof and restore on a USB-C drive, an SMB server, iCloud Drive, each cloud | S |
| 0.2 `ArchiveEngine`: extract the three copy loops, per-item folder, Archive tab unchanged, all archive tests green | M to L |
| 0.3 `MemoryStore` (`memories.sqlite`), item identity, status flags, archive-list index | M |
| 0.4 `Protection` applied at every favorites site, guard test | S to M |
| 0.5 `ArchiveRestore.toPhotos` returns the new ID and sets the capture date; `BringBack` linking and repair pass | S |

**Phase 1: the MVP for the next version. About 8 to 11 more weeks.**

| Item | Effort |
|---|---|
| 1.1 Memories tab and home (M0), Years, status line and marks | M |
| 1.2 Events & trips in Memories: suggestions, freeze, rename (M7, M8) | M |
| 1.3 Children by album and by hand, birth date, age timeline, child page (M1, M5, M6) | M |
| 1.4 Save to my drive with the folder layout (M12, `ArchiveLayout`) | M |
| 1.5 Bring back from item, event, year (M13) | M |
| 1.6 Make room from Memories into the existing removal flow (M14) | S |
| 1.7 Milestones: rules table, suggestion cards, confirm, hand-made (M9) | M |
| 1.8 Best of the year: scoring, review, protect (M10); aesthetics on iOS 18+ | M |
| 1.9 Immersive viewer without music (M11), Reduce Motion | M |
| 1.10 `MemoryIndexer` stages B and C, background task | M |
| 1.11 Pro gates, upgrade sheet lines | S |
| 1.12 Children & privacy screen, erase actions, `PRIVACY.md` and in-app text (M15) | S |
| 1.13 Sample data (`--demo-memories`), UI tests, crawler, screenshots, accessibility pass | M |

Total to a TestFlight build of Phase 1: roughly **11 to 15 weeks**. If that is too long for one version, the natural cut is to ship 1.1 as Phase 0 plus items 1.1, 1.2, 1.4, 1.5, 1.6 (years and events, save, bring back, make room: the research report's "Family Archive by Year"), about 6 to 8 weeks, and 1.2 as the Vault.

**Phase 2: later versions.**

| Item | Effort | Gate |
|---|---|---|
| 2.1 Child matching ("Find them for me"): enrollment, embedder, review, thresholds (M2 to M4) | L (4 to 6 weeks) plus model licensing | Counsel's written answer |
| 2.2 "Play the year" with music | M | Licensed tracks |
| 2.3 Reminder before a birthday with last year's best | S to M | none |
| 2.4 "Check my saved copies" | S | none |
| 2.5 Videos: several frames, better first-steps and first-words candidates | M | none |
| 2.6 Place names for events | S | Privacy decision (question 10) |
| 2.7 New-phone carry-over with cloud identifiers | M | none |
| 2.8 Index file per year on the storage; print-ready export | S to M | none |
| 2.9 Both parents, one archive (research F5) | L | Needs the index file |

### 10.4 Test plan

Unit tests (pure logic, the existing style: `XCTestCase`, `@testable import SmartPhotoVault`, small `photo()` and `insight()` builders as in `FreeUpGroupsTests`, a fixed `now`, a temporary file per store test as in the inventory tests):

| New test file | What it proves |
|---|---|
| `MemoryStoreTests` | Create, reopen, schema version; erase removes the files; deleting a child removes its rows; nothing is written to `inventory.sqlite` |
| `MemoryStatusTests` | The three states from the two flags; status follows archive, removal and bring back; an item deleted outside the app with no copy is hidden, not shown as Saved |
| `ItemIdentityTests` | Child, event, milestone and protected survive photo-ID change; repair pass re-links by time, size and digest; never links two items to one photo |
| `ArchiveLayoutTests` | Path for child, year, event; name cleaning; same-title collision; two children → `Family`; no date → `Undated`; unconfirmed event → year folder; rename does not change old paths |
| `ArchiveEngineTests` | Per-item folders with a temporary directory; already-saved items are skipped; one flush per batch; a failed item leaves no record; allowance respected. Plus the existing archive suites unchanged |
| `ProtectionTests` | Every group from `CleanupGrouper`, every `SmartGrouper` group, `DuplicateRemovalPlan`, `TidyTotals`, `ArchivedOnPhone.places` and `ArchiveCompletion.removable` exclude a protected photo; a protected photo is the one kept in a look-alike set; `testProtectedPhotosAreNeverOfferedAnywhere` |
| `MilestoneRuleTests` | Each rule fires inside its age window and not outside; wording is a question for inferred rules; a rejected rule is not offered again; no rule fires without a birth date |
| `ChildAgeTests` | "2 years 3 months" across month ends, leap days, time zones, before birth |
| `BestOfTests` | Favorites and milestone covers always in; month and event spread; look-alike extras out; deterministic order; works with no aesthetics score (iOS 17 path) |
| `MemoryGroupTests` | Freezing an event; later photos offered as additions; lower minimum does not change the Archive tab's groups |
| `ChildMatcherTests` (Phase 2) | With made-up vectors: strict, loose and reject thresholds; age-band selection; a rejection is remembered; no vector stored for a non-match |
| `ProPlanTests` additions | Each new `ProFeature` is Pro only; grandfathering unchanged; losing Pro hides nothing already made |
| `RecognitionTests` additions | Every new milestone label exists in the iPhone's own label list (the existing check) |
| `ArchivedRecordTests` additions | Records saved before the new optional field still decode |
| `CheckInTests` additions (Phase 2) | Birthday reminder text; no calendar title stored |

Privacy tests: the Memories source files reference no `URLSession` or networking type (a source-scan test); `faces.sqlite` has the backup-exclusion flag set after creation; the activity log contains no child name or title after a full save / bring back / erase cycle.

UI tests (existing pattern: launch arguments `--skip-welcome`, `--demo`, `--pro`; add `--demo-memories` backed by `DemoLibrary`, which already has a party, a 4-day trip and videos):

- `testMemoriesTabOpensAndEveryCardOpens` (mirrors `testEveryFreeUpRowOpens`).
- `testFreeUpIsStillTheLaunchTab`, `testArchiveAndMoreAreUnchanged` (guards for the hard rule).
- `testAddChildByAlbumShowsAgeAndYears`.
- `testSuggestionCanBeKeptRenamedOrSkipped`.
- `testSaveNeedsSignOff`, `testBringBackNeedsSignOff` (button disabled until ticked, like `testCategoryRemovalNeedsSelectionAndSignOff`).
- `testProtectedPhotoCannotBeSelectedInFreeUp`.
- `testSecondChildShowsProSheetOnFree`, `testSecondChildOpensWithPro`.
- `testEraseMemoriesDataReturnsToFirstTime`.
- `CrawlerUITests` extended to the new tab (no dead buttons or dead ends, tap depth to any memory at most two); `StoreScreenshotsUITests` gets the new screens.
- `testHelpAndPrivacyKeepEveryParagraph` updated with the new paragraphs.

On a device (owner, added to `PHONE_TEST_CHECKLIST.md`, throwaway items only):

- Save a child-year to a USB-C drive, a home server, Google Drive, OneDrive, Dropbox; open the folders on a computer and confirm the layout reads well.
- Make room, confirm Apple's prompt, then Bring back; check the photo returns with its date, as a Live Photo or with its edit where it had one, and reappears on the child's page.
- Unplug the drive and try Bring back; turn off Wi-Fi for the server; sign out of a cloud. Each must fail kindly and change nothing.
- A 50K library: time to first content, a full indexing pass on the charger overnight, battery and warmth.
- Threshold calibration for best-of (and, in Phase 2, matching) on the owner's own library, nothing uploaded.
- VoiceOver, largest text size, dark mode, Reduce Motion on every new screen.

CI: no workflow change needed; new tests join the existing `SmartPhotoVaultTests` and `SmartPhotoVaultUITests` targets (`project.yml`). StoreKit-dependent paths stay device-only, as today.

---

## Appendix: what was and was not checked for this spec

- **Read in full or in the relevant part (branch `origin/release/1.0.1`):** `ArchiveProof.swift`, `ProTier.swift`, `RootView.swift`, `InventoryStore.swift`, `Brand.swift`, `PhotoInsights.swift`, `SmartPro.swift`, `FreeUpGroups.swift`, `Recognition.swift`, `SmartGroups.swift`, `ScanRecords.swift`, `ArchiveBasket.swift`, `project.yml`, `PrivacyInfo.xcprivacy`, `PRIVACY.md`; the record, restore and removal parts of `ArchivedView.swift` and `ArchivedRemoval.swift`; the local copy loop and the outline of the cloud loops in `PhotoArchiveView.swift`; the start of `PhotoInventory.swift`; one test file and the UI test names.
- **Read as declarations only:** `VerifiedArchive.swift`, `CloudFolders.swift`, `CheckIns.swift`, `CheckInCenter.swift`, `ProStore.swift`, `PreviewViewer.swift`.
- **Not read:** `CloudArchives.swift`, `GoogleDrive.swift`, `DriveStreamUpload.swift`, `CloudStreaming.swift` bodies (upload internals), `SmartProViews.swift`, `CheckInViews.swift`, `DashboardView.swift`, `StorageCheckup.swift`, `WelcomeStory.swift`, `ACTION_AUTHORIZATION.md`. Statements about them rest on their call sites and signatures.
- **Not verified, flagged where used:** every timing and size estimate; sub-folder bookmark behavior on external storage; backup exclusion behavior; whether Photos keeps the capture date on bring back for all formats; which extra Vision labels exist; the App Store privacy-label reading; all legal points.
- The working-tree `CLAUDE.md` describes some older states (for example five tabs in one place and three in another); where it differs from the 1.0.1 source, the source was followed.
