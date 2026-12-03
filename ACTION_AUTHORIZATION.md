# Consequential actions and user authorization

Draft for review by qualified counsel before shipping any deletion, transfer, or paid storage feature. This is product authorization copy.

## Review and confirm

Before approval, show the exact action, selected items, source and destination accounts, full-resolution copy that will remain, storage and cost implications, and recovery deadline if known. Use an unchecked **I understand and authorize these changes** control, an action-specific confirmation button, and a visible **Cancel** button. Open any required system or provider confirmation separately.

### Delete from Apple Photos

> I authorize Smart Photo Vault Inventory to delete [count] selected items from Apple Photos. If iCloud Photos is on, these items will also be deleted from iCloud Photos and synced devices. Apple normally keeps deleted items in Recently Deleted for up to 30 days unless they’re permanently deleted sooner. A verified full-resolution copy will remain in [destination and account], last checked [time]. [If applicable] This leaves one full-resolution copy. If that copy is lost, you could lose these items permanently.

Button **Delete [count] items from Apple Photos**. Use accurate provider-specific effects and recovery periods for any other provider.

### Delete reviewed items from Apple Photos (Clean categories)

Used when someone deletes items they picked one by one from a Clean category (screenshots, GIFs, Live Photos, slo-mo, time-lapse, panoramas, or the "Maybe saved from chats or the web" guess). Nothing is pre-selected, favorites can't be selected, and bursts stay review-only.

> I authorize TidyAway to delete [count] items I selected from [category] in Apple Photos. These items are not duplicates: unless I archived them elsewhere, Apple Photos holds the only copy. If iCloud Photos is on, they will also be deleted from iCloud Photos and synced devices. Apple normally keeps deleted items in Recently Deleted for up to 30 days unless they're permanently deleted sooner; after that they can't be recovered.

Button **Delete [count] items from Apple Photos**.

### Turn Live Photos into stills (dev round item 6, pending owner and counsel)

Used in More types › Live Photos to stills. Nothing is pre-selected; favorites, protected items and Live Photos in an iCloud Shared Library are never offered. TidyAway first adds a new still photo for each picked Live Photo (same date, place, hidden setting and albums; the edited look for an edited one), checks it is in Photos, and only then asks Photos to delete the Live Photo. The checkbox is the short sign-off below; this full text sits behind (i).

> I authorize TidyAway to turn [count] Live Photos I selected into still photos. For each one, TidyAway adds a new still photo to Apple Photos with the same date, place and albums, checks that it is there, and then deletes the Live Photo, including its short video. An edited Live Photo keeps its edited look; the unedited original goes with the Live Photo. If iCloud Photos is on, the Live Photos will also be deleted from iCloud Photos and synced devices. Apple normally keeps deleted items in Recently Deleted for up to 30 days unless they're permanently deleted sooner; after that the videos can't be recovered.

Button **Make [count] stills · saves [size]**. If Apple's confirmation is cancelled, the stills stay and the button becomes **Delete [count] Live Photos**, with the same sign-off.

### Short sign-off (disclosure v2, approved by the owner 2026-11-21, pending counsel)

Used on every Apple Photos deletion from the Free up tab. The checkbox line is short; the full wording above for that kind of deletion (duplicates or reviewed items) stays one tap away behind an (i) button next to it.

> I understand these leave Photos and iCloud and can be recovered for 30 days.

- One sign-off may cover a whole batch: several duplicate groups, or every item the user selected in a list. The screen still shows the count and size of exactly what will go, and Apple's own confirmation still follows.
- "Select all" is allowed, but nothing is ever pre-selected: the user taps to select. Favorites can't be selected, one copy of each duplicate group is always kept, and bursts stay review-only.
- After deletion, say items were moved to Recently Deleted and that space returns once it is emptied. Never say "freed" before then.

### Archive destinations: add only, plus extra copies the person picks

Changed by the owner 2026-11-29 (was "never deletes or changes anything there"). Shown on the Archive screen:

> TidyAway only adds copies to your archive. It never changes anything there, and deletes there only extra copies of the same item that you pick in Get back › Duplicate copies, always keeping one.

### Delete extra archive copies (Get back › Duplicate copies, pending counsel)

Offered only for an original archived more than once. The first copy made always stays and can't be selected; nothing is pre-selected. Before each extra copy goes, TidyAway checks the copy that stays is still there; if it can't, the extra stays.

Checkbox line:

> I understand one copy of each stays and the extras are deleted where they're archived.

Full text behind (i):

> I authorize TidyAway to delete [count] extra copies from the places they are archived. One copy of each item always stays, and TidyAway checks that it is still there before each extra copy goes; if it can't, that extra copy stays too. Google Drive, OneDrive and Dropbox move deleted copies to their bin, where they can usually be restored for about 30 days. Copies in a Files folder, on a drive or on a home server are deleted for good. Nothing in Apple Photos changes.

Button **Delete [count] extra copies**.

### Copying something already archived

Before a copy, items already archived (same Photos item, or same original fingerprint) are named with where and when. **Skip these** removes them; copying them again needs the **Copy them again anyway** switch on, then the usual sign-off.

### Copy to cloud storage

> I authorize copying [count] items, including [files and metadata], to [provider and account]. The transfer will use approximately [size] and may cost [amount or pricing basis]. Existing copies stay where they are.

Button **Copy [count] items to [provider]**. Ask separately before removing any source copy.

### Archive and make smaller (Large videos, Pro, pending counsel)

Dev round item 5 (approved by the owner 2026-12-02). One sign-off covers the batch: copying the originals that have no verified archive copy yet, checking each copy, then adding a smaller copy of each to Apple Photos. Only a video with a verified copy is made smaller; nothing leaves Photos in this step. Favorites are never offered.

Checkbox line:

> I approve copying these [count] videos to [destination] and adding smaller copies to Photos.

(One video: "I approve copying this video to [destination] and adding a smaller copy to Photos.")

Full text behind (i):

> I authorize TidyAway to copy [count] videos to [destination], check each copy, and only then add a smaller copy of each to Apple Photos. Videos already archived are not copied again. The originals stay in Photos until I remove them separately, with their own sign-off and Apple's confirmation. This step frees no space.

Button **Archive and make smaller**. Removing the originals afterwards uses the short sign-off (disclosure v2), checks again that each still has a verified archive copy, and then Apple's confirmation.

### Restore or change billing

- **Restore [count] items to [location]** — Show the destination, whether restoration adds copies, expected transfer size, wait time, and charges.
- **Start plan at [price] per [billing period]** — Show total price, renewal, cancellation, provider charges, and retrieval or exit fees before confirmation.

## Evidence and execution

- Bind authorization to the exact items and operation, disclosure version, source and destination, verification evidence, timestamp, and an operation ID. A change in scope, destination, cost, or evidence requires fresh approval. Verify the destination again immediately before removing anything.
- Record consent and execution separately. Show a receipt with what succeeded, failed, or was cancelled. Preserve exact evidence only as long as necessary, with a documented retention and deletion policy. Avoid retaining photos, file names, or credentials in receipts.
- Block removal when a destination cannot be verified or restored, when permissions change, or when the effects on shared items, edits, albums, or favorites are uncertain. No permanent purge in the initial release.
- Obtain legal review of the wording, receipt and retention design, jurisdiction-specific requirements, billing disclosures, and whether a formal electronic signature is needed. Update the privacy policy and App Store disclosures as storage and data handling change.

The present app scans resources already available on the iPhone. Any future retrieval of a cloud original, photo deletion, or provider upload requires its own review and authorization.

## References

- [Apple App Review Guidelines, privacy](https://developer.apple.com/app-store/review/guidelines/#privacy)
- [Apple Photos deletion and recovery](https://support.apple.com/en-us/104967)
- [U.S. E-SIGN Act general rule](https://uscode.house.gov/us/usc/119-124/t15/s7001/)
