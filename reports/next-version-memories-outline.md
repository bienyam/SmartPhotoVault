# Next version: "Memories made simple" (outline, 2026-12-01)

Owner brief (Ben): organize, archive on demand, retrieve quickly, and delete to free up space, all **very easy**, far simpler than iCloud and the Photos app, which most people don't fully understand. Includes the **Kids' Memory Vault** (reports/kids-memory-vault-idea.md). Target: the next version after the 1.0.2 fixes release (working name 1.1). Nothing ships without Ben approving the mockup and spec; this changes what users see.

## The promise
"Your photos, organized for you, safe on storage you own, back in a tap, with room to spare."

## Design principles
1. **One idea per screen, plain words.** No "library", "sync", "optimize storage", "shared library" jargon. Say "on your phone", "saved to your drive", "bring back".
2. **Always visible status.** Every memory shows where it lives in one glance: On phone / Saved / On phone + saved. No hidden states like iCloud's.
3. **AI suggests, you decide.** Every grouping, milestone and delete is a suggestion the person confirms. Nothing deleted without OK (confirmed twice), every copy checked first (existing 1.0.1 rule).
4. **Find anything in two taps.** By person (child), by year, by event/trip, by milestone. No search syntax.
5. **Apple-quality calm.** Generous space, real photos large, gentle motion, immersive full-screen viewing; brand colors from Sources/Brand.swift; SF fonts; Dynamic Type; dark mode.
6. **On-device and private.** Photos never go anywhere except the person's own storage. Child recognition and milestones stay on the phone, deletable.

## The four jobs (pillars)
### 1. Organize (automatic, gentle)
- On-device grouping into **People** (the person names each child once, from a few photos), **Years**, **Events & trips** (date + place clusters), **Milestones** (see Vault).
- Shows suggestions as cards: "Looks like Abby's 3rd birthday, Mar 2026. Keep as an event?" Accept / rename / skip.

### 2. Kids' Memory Vault (the heart)
- One page per child: age-aware timeline ("Abby, 2 years 3 months"), milestone cards ("Abby's first steps", "First day of school"), favorites per year.
- AI proposes milestones from age + scene + video; the parent names/confirms. Never auto-labels.
- **Immersive viewer:** full-screen, high-quality framing, slow Ken Burns on stills, videos play, gentle music optional, swipe through a child's year. "Play Abby's 2026."
- The vault's chosen best are **protected**: never suggested for deletion, always kept on the phone unless the parent says otherwise.

### 3. Archive on demand + retrieve quickly
- "Save this year / this event / this child's 2024 to my drive" in one tap. Folders on the person's own storage are human-readable: `TidyAway/Abby/2026/First steps/`.
- Clear status per item and per group; one tap **Bring back** to the phone (full quality), from any view (person, year, event).
- Works with existing destinations (Google Drive, OneDrive, Dropbox, home server; plug-in drive when Ben has finished testing).

### 4. Free up space (calm, honest)
- "Make room" shows what is safely saved and can leave the phone, never the protected best.
- Existing verified-delete flow (checked copy, confirmed twice, can come back).
- Before birthdays/holidays (calendar, Pro): "Abby's birthday is Saturday. Make room and bring back last year's best?"

## Free vs Pro (proposal, Ben decides)
- Free: organize by year/event, Vault for one child, archive first 5 GB, bring back, free up space.
- Pro: unlimited children and milestones, immersive "Play the year" with music, event prep, unlimited archive.

## Known constraints
- No Apple People/faces API for third-party apps; TidyAway does its own on-device matching after the parent picks the child once.
- Child face matching needs a legal check (state biometric laws) before release.
- Milestones are suggestions; first words etc. live in video or memory.
- Must reuse 1.0.1 archive/verify/restore machinery; no new servers.

## Deliverables now
1. Build spec against the shipped code (reports/next-version-memories-spec.md).
2. Clickable Apple-quality mockup (mockups/next-version-memories/index.html), for Ben's approval before any code.
