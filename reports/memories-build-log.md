# Memories 1.1 build log

Integration branch: `memories/1.1`, cut from `origin/main` at `a95aa54` on 2026-12-01. PRs go into `memories/1.1` only; nothing merges into `main`.
Design (source of truth): `mockups/next-version-memories/index.html`, `reports/next-version-memories-spec.md`, `reports/next-version-memories-plan.html`, `reports/next-version-memories-outline.md`, `reports/kids-memory-vault-idea.md`.

## Decisions in force (plan ★ defaults, easy to change)
Memories is the 4th tab, second in the bar; Free up stays the launch tab. No child face matching (album or hand-pick; "Find them for me" is a Coming later stub). Two children → saved once under `Family/`. Plain folder titles, date only on a clash. Sign-off on every Save and Bring back. Protected is TidyAway-only. Free: one child, this year's best, 5 GB. iOS 17. Backups hold names, birthdays, events, milestones, never face data. No place names, no music. 1.0.x copies show as Saved where they are.
Open: decision #1 (full Phase 1, or "Family archive by year" 1.1 with the Vault in 1.2). Phase 1 screens wait for it.

## Phase 0
| Item | State | PR / evidence |
|---|---|---|
| 0.1 Device-test checklist (sub-folders) | Ready for Ben | `reports/memories-device-test-subfolders.md` |
| 0.2 `ArchiveEngine` extraction (zero behaviour change) | In progress | |
| 0.3 Memories database, identity through delete and bring back | Not started | |
| 0.4 Protected best, excluded beside every favorites check | Not started | |
| 0.5 Bring back re-links a photo to its memories | Not started | |

## Deviations and points raised with Ben
- Proposed (not done): for Files destinations, remember the picked folder plus a sub-path instead of a bookmark of each deep folder (spec 4.2 fallback as the primary). Needs Ben's yes.
- Mockup note on the Event screen mentions place names ("Pine Lake"); the ★ decision is no place names, so events are named by moment or date.
- Mockup note on Make room says its sign-off sentence is shorter than 1.0.1's; the build uses `ACTION_AUTHORIZATION.md` wording only.

## Log
- 2026-12-01: branch cut, design files copied into `reports/` and `mockups/`, device-test checklist written.
