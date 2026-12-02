# TidyAway 2.0 "Memories" build log

Release: **TidyAway 2.0 "Memories"** (owner, 2026-12-01), the full Phase 1 as one release, Vault included, no face matching. Phase 2 (face matching, music, birthday reminder) stays out. Branch name stays `memories/1.1`. `MARKETING_VERSION` stays as it is until the release is prepared (1.0.2 ships from main first); set it to 2.0 then and flag it.

Integration branch: `memories/1.1`, cut from `origin/main` at `a95aa54` on 2026-12-01. PRs go into `memories/1.1` only; nothing merges into `main`.
Design (source of truth): `mockups/next-version-memories/index.html`, `reports/next-version-memories-spec.md`, `reports/next-version-memories-plan.html`, `reports/next-version-memories-outline.md`, `reports/kids-memory-vault-idea.md`.

## Decisions in force (plan ★ defaults, easy to change)
Memories is the 4th tab, second in the bar; Free up stays the launch tab. No child face matching (album or hand-pick; "Find them for me" is a Coming later stub). Two children → saved once under `Family/`. Plain folder titles, date only on a clash. Sign-off on every Save and Bring back. Protected is TidyAway-only. Free: one child, this year's best, 5 GB. iOS 17. Backups hold names, birthdays, events, milestones, never face data. No place names, no music. 1.0.x copies show as Saved where they are.
Phase 1 groundwork (Memories tab second in the bar, Years, status marks): draft PR #107, held until decision #1 and Phase 0 are in.
Decision #1 (owner, 2026-12-01): one release, the full Phase 1 ("I don't want to publish bits and pieces").
Sub-folders (owner, 2026-12-01): "Picked folder plus path" for Files destinations (spec 4.2 fallback is the design). Part B skipped: no test-only More entry, no TestFlight build. Ben runs Part A when he can.

## Phase 0
| Item | State | PR / evidence |
|---|---|---|
| 0.1 Device-test checklist (sub-folders) | Merged with the docs (b573748); Ben runs Part A | #102, `reports/memories-device-test-subfolders.md` |
| 0.2 `ArchiveEngine` extraction (zero behaviour change) | **Merged** 2026-12-01 (ac0ce8b) after Ben's approval | #103; per-item folders #108; review tests #124 |
| 0.3 Memories database, identity through delete and bring back | **Merged** 2026-12-01 (8ab29c9) | #104 |
| 0.4 Protected best, excluded beside every favorites check | **Merged** 2026-12-01 (041beac) | #105 |
| 0.5 Bring back re-links a photo to its memories | **Merged** 2026-12-01 (1fd6b94) | #106 |

## Deviations and points raised with Ben
- APPROVED (2026-12-01): for Files destinations, remember the picked folder plus a sub-path instead of a bookmark of each deep folder (spec 4.2 fallback as the primary). Recorded in the spec.
- Mockup note on the Event screen mentions place names ("Pine Lake"); the ★ decision is no place names, so events are named by moment or date.
- Engine PR #103 is a pure move. Per-item folders (spec 4.2) follow in a separate PR once the device test is back, so the risky extraction stays reviewable on its own.
- Bring back does not yet set the capture date on the new Photos item; device test step 5 decides whether Phase 1 must.
- The mockup has no "N on your iPhone · N saved" line (spec 4.5); the build follows the mockup: a counts card (On phone / Both / Saved) plus "N items are only on this iPhone. Save them and they are safe on your own drive." Year cards show one chip: where most of the year is.
- Mockup's "Saved" text colour (#186642) is not a Brand role; the build uses `Brand.safe`. New Brand roles for marks drawn over photos: `photoGlass`, `onPhotoGlass`, `savedBadge`, `shield`.
- Mockup note on Make room says its sign-off sentence is shorter than 1.0.1's; the build uses `ACTION_AUTHORIZATION.md` wording only.

## Log
- 2026-12-01: branch cut, design files copied into `reports/` and `mockups/`, device-test checklist written.
- 2026-12-01: PRs #103 (engine), #104 (database), #105 (protected), #106 (bring back re-link) opened into `memories/1.1`; waiting for CI.
- 2026-12-01: CI runs one macOS job at a time (30 to 50 min each), so the PRs are queued. #103's release build passed. Draft #107 (Phase 1 groundwork) opened.
- 2026-12-01: Ben approved "Picked folder plus path", one full-Phase-1 release, and the name TidyAway 2.0 "Memories".
- 2026-12-01: #103 all green (simulator, ui-crawl, iphone-package, release). Approval note sent to Ben.
- 2026-12-01: Phase 1 (one full release, 2.0 "Memories") started as draft PRs stacked on #106: #107 tab shell, #109 events, #110 children, #111 home + set up a child + suggestion review, #112 child page + viewer, #113 milestones, #114 folder layout, #115 best-of logic, #116 sample family + insight pass, #117 Children & privacy + privacy text, #118 Saved-only previews. Their CI was paused to let Phase 0 through; a release build of the top of the stack checks they compile.
- 2026-12-01: Ben approved all six mockup changes ("Approve all six"); recorded at the top of the spec. Still waiting on: approval of #103, the Best of the year review design.
- 2026-12-01: Save to my drive #119 (merges #103 + #108 in; engine gains per-item folders for Google Drive, OneDrive and Dropbox), Bring back #120, Make room #121 (the shipped removal screen, unchanged). Deviation flagged: Make room rows start off (rule: nothing pre-selected), the mockup had them on.
- Phase 1 not yet compiled in CI: one release build of the top of the stack (memories/make-room, run 46693631605) is queued; test runs on the drafts are paused until Phase 0 is through.
- 2026-12-01: Ben approved the Best of the year review design as proposed ("Approve as described") and about 60 per child per year. Recorded in the spec.
- 2026-12-01: Ben approved #103 ("Approve #103"); merged (ac0ce8b) on green CI (runs 46684481281, 46684481183). #102 (docs, b573748) and #105 (041beac) merged. #108 retargeted to memories/1.1 and brought up to date; #106 retargeted to memories/1.1 (its simulator job was lost on the runner, re-run).
- 2026-12-01: independent review of #103 found no behaviour change; follow-up tests for the failed drive flush, Google Drive and OneDrive/Dropbox paths in #124.
- 2026-12-01: first Phase 1 compile build failed on two errors (a duplicate `videos` in MemoriesTab, a needless `Equatable` on Save's prepared list); fixed at their origin PRs (#113, #119) and merged forward.
- Lessons: retarget the next stacked PR before merging and never delete a base branch; pushing many stacked branches restarts every PR's CI, so one release build on the top is the compile check.
- 2026-12-01: merge approach for the Phase 1 stack (#107, #109 onward), approved by the coordinating session under build-process autonomy (memories/1.1 only, not main): the full suite runs on the top of the stack; then PRs merge bottom-up into memories/1.1, each retargeted first and each with its own release build green. If any lower PR gets a new commit after the top's full run started, the top is rebuilt and the full suite runs again before more merges (checked by SHA). After the last merge, the full suite runs once on memories/1.1 itself.
- 2026-12-01: Phase 0 complete: #106 (1fd6b94), #108 (9d0142c) and #124 (294a72f) merged on green CI.
- 2026-12-01: the Phase 1 stack was synced once with memories/1.1 (only #119 conflicted, in the engine: cloud and Google Drive sub-folders kept, flush from #124 kept). First top-of-stack run failed only on UI tests (page identifiers hiding bottom-bar buttons, the second-child test, the crawler's time budget); fixed at their origin PRs. Full suite and release build then green on the top (memories/gaps c20da09, runs 46735107517 and 46735107064). Every stacked branch checked unchanged against the SHAs saved when that run started; each PR's own release build re-run at that SHA before it merges.
- 2026-12-01: Phase 1 stack merged bottom-up into memories/1.1 (#107, #109 to #123), each with its own release build green at the SHA the top's full suite tested. Squash merges leave each next PR on the old commits below, so before each merge memories/1.1 was merged in with the "ours" strategy only after checking that memories/1.1's files equalled the previous PR's; each merge commit's tree was checked identical to the tested SHA's (no file changed). One push hit a GitHub 500; an empty commit (same tree) refreshed the PR. memories/1.1 (5a2d381) has exactly the files of the tested top (c20da09). Final full suite on memories/1.1: runs 46777855153 (tests) and 46777859798 (release).
