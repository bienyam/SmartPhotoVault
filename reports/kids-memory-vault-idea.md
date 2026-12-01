# Kids' Memory Vault (owner idea, 2026-12-01)

**Status:** on the radar, owner wants to build it ("we should do it"). Not scheduled. Needs a design pass and Ben's go before any code.

## Ben's vision
- Identify each child, their age at each photo, the specific events and milestones.
- AI proposes the main milestones and names them, e.g. "Abby's first steps", "Abby's first word", first day of school, first birthday; the parent confirms, edits or rejects each one (AI suggests, the parent decides).
- Keep those memories safe and organised.
- Apple-quality design: clean, calm, high-quality framing, immersive full-screen display for enjoying the memories, not just a grid.

## What the research says (reports/photo-memories-painpoints-2026-12.html)
- Strongest evidenced pain: parents delete kids' photos for space and regret it (64% deleted, 67% of those regret it); ~61% have lost important ones. The vault answers both: the best moments are kept and protected first.
- Fits the recommended builds: "Best of the Year" (curation) + "Family Archive by Year" (safe copies on the parent's own storage).

## Constraints to design around
- **No Apple People/faces API** for third-party apps (confirmed on Apple's developer forums). Recognising "which child" needs TidyAway's own on-device matching, or the parent picks the child once from a few photos / their own albums.
- **Child biometrics:** on-device face matching of children needs a legal review (state biometric laws, COPPA-adjacent concerns) before shipping. Keep everything on device, never uploaded, deletable.
- **Milestones from photos are inferences.** "First steps" or "first word" often live in videos or a parent's memory, so the app proposes candidates (age + scene + video) and the parent names and confirms them. Never auto-label without confirmation.
- Age needs each child's birth date, entered by the parent.
- On-device tools available: Vision aesthetics score, face capture quality, image feature prints (iOS 18+), PhotoKit dates/places.

## Next step when Ben says go
A clickable mockup of the vault (child timeline, milestone cards, immersive viewer) for Ben to react to, then a spec and a legal check on child face matching.
