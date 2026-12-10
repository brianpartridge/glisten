# Spike #96: Photos cloud identifiers

Status: closed. #96 is done. This file is a record of the spike. The "Photo Cloud IDs" debug menu section and the branch `claude/photo-cloud-identifier-spike` are removed, so the test steps in section 4 cannot run as written. `AGENTS.md` ("Album and photo identifiers") holds the facts that the app uses. The design in section 5 is the first design. The app uses the design of the #96 "Handoff plan (2026-12-02)" comment.

Issue: brianpartridge/glisten#96. The app stores Photos local identifiers in `profiles.selectedAlbumIdentifier` and `brushingEvents.photoLocalIdentifier`. These values sync, but each device has different local identifiers. The question: can a `PHCloudIdentifier` give one stored value that works on each device?

## 1. Viability questions

The device test must answer these questions. Each answer names the test cases that give it.

The cloud ID option works if all of these are true:

- V1. A user album cloud ID from device A resolves on device B to the same album, with the same title, and with no error. In both directions. (T2, T3)
- V2. An event photo cloud ID from device A resolves on device B to the same photo. (T3)
- V3. On one device, the round trip gives the same local ID ("back: ... (same)"), and the cloud ID text does not change between runs. (T1)
- V4. A rename keeps the same cloud ID, and the old cloud ID still resolves. (T6)
- V5. The batch for one profile album and 5 event photos takes less than about 100 ms. A batch of 500 photos takes less than about 2 s. (T1, T9)

The cloud ID option does not work if one of these is true:

- N1. With iCloud Photos on for both devices, the album cloud ID from A gives `3201 identifierNotFound` on B after the album shows in the Photos app on B. (T2, T3)
- N2. A cloud ID resolves to a different album or photo on B. (T2, T3)
- N3. The cloud ID of one album changes between runs on one device, or after a rename. (T1, T6)
- N4. A small batch takes more than about 1 s. (T1, T9)

These results do not stop the option, but they change the fallback design:

- Smart albums, shared albums, or limited access fail. (T4, T5, T8)
- Devices with iCloud Photos off fail. (T10)
- A deleted photo gives an error other than `3201`, or a match to another photo. (T7)

## 2. Facts from the SDK

Source: Xcode 27.2 (build 27B52), iPhoneOS27.2.sdk. This Mac has no iOS 26 SDK. The availability annotations show the iOS version of each API, so an answer for iOS 26 comes from the annotations.

Files, below `Platforms/iPhoneOS.platform/Developer/SDKs/iPhoneOS27.2.sdk/System/Library/Frameworks/Photos.framework/`:

- `Headers/PHCloudIdentifier.h`
- `Headers/PHError.h`
- `Modules/Photos.swiftmodule/arm64e-apple-ios.swiftinterface`

### 2.1 What the API covers. Confirmed in the headers

- The class comment of `PHCloudIdentifier` says that it is an identifier "for a PHAsset or PHCollection". `PHCollection` is the superclass of `PHAssetCollection` (albums) and `PHCollectionList` (folders). See `PHCollection.h`, `PHAssetCollection.h` and `PHCollectionList.h`. So the API covers albums and folders, not only photos.
- `cloudIdentifierMappings(forLocalIdentifiers:)` takes `[String]`. It does not take objects, so it does not say a type. Swift signature from the `.swiftinterface`:

  ```swift
  public func cloudIdentifierMappings(forLocalIdentifiers localIdentifiers: [String]) -> [String : Result<PHCloudIdentifier, any Error>]
  public func localIdentifierMappings(for cloudIdentifiers: [PHCloudIdentifier]) -> [PHCloudIdentifier : Result<String, any Error>]
  @available(iOS 27, tvOS 27, macOS 27, visionOS 27, *)
  public func localIdentifierMappings(forSynced cloudIdentifiers: [PHCloudIdentifier]) -> [PHCloudIdentifier : Result<String, any Error>]
  ```

- The fallback by "media content matching" applies only to `PHAsset` local identifiers. The comment on `localIdentifierMappingsForCloudIdentifiers:` says this. So an album has no content fallback.

Not confirmed in the headers: smart albums and shared albums. The headers do not name them. T4 and T5 test them.

### 2.2 Results and errors. Confirmed in the headers

- Each method returns one mapping for each identifier. In Swift, each mapping is a `Result`. In Objective-C, `PHCloudIdentifierMapping` has `cloudIdentifier` and `error`, and `PHLocalIdentifierMapping` has `localIdentifier` and `error`. The value is nil when there is an error.
- `PHPhotosErrorIdentifierNotFound` (3201): no record has the identifier. Both mapping types use it.
- `PHPhotosErrorMultipleIdentifiersFound` (3202): a cloud identifier matches more than one record. The matching local identifiers are in the user info at `PHLocalIdentifiersErrorKey`. This happens with the media content fallback, when the cloud record has not synced to the device and two photos have the same content.
- The header comment names this case `PHPhotosErrorMultipleLocalIdentifiersFound`, but `PHError.h` has only `PHPhotosErrorMultipleIdentifiersFound = 3202`. The comment uses an old or wrong name.
- Other `PHPhotosError` codes in `PHError.h` that can apply: `internalError` (-1), `accessRestricted` (3310), `accessUserDenied` (3311), `operationInterrupted` (3301, "transient error"), `libraryVolumeOffline` (3114), `limitExceeded` (3307, iOS 26.1). The headers do not say which codes a mapping call can give, other than 3201 and 3202.

### 2.3 Store the value as TEXT. Confirmed in the headers

- `archivalStringValue` and `init(archivalStringValue:)` are the string form. They are available from iOS 18.2. The init is failable. So the app can store the cloud ID as TEXT on iOS 26.
- The header says that the archival format "is compatible with" strings from `stringValue`.
- `stringValue` and `init(stringValue:)` are deprecated in iOS 27. Use the archival API.
- `PHCloudIdentifier` conforms to `NSSecureCoding` and `NSCopying`, and is `Sendable` in Swift.

Not confirmed: the length and the format of the string. The device report shows real values.

### 2.4 Requirements. Confirmed in the headers

- Availability: the mapping methods need iOS 15. `localIdentifierMappings(forSynced:)` needs iOS 27. The app targets iOS 26, so a call to `forSynced:` needs `if #available(iOS 27, *)`.
- iCloud Photos: the class comment says that cloud identifiers "work best" with iCloud Photos on. They "also work" on libraries with no iCloud Photos, also on a device that was never signed in. Between two devices with iCloud Photos off, the lookup falls back to media content matching, so only photos can match.
- Speed: each method comment says that it "can be very expensive". Apple tells clients to call it in batches, one time after a load from storage and one time before a save.
- Authorization: the headers state no authorization requirement for the mapping methods. Not confirmed. T8 tests limited access.
- The headers have no API that tells if iCloud Photos is on. The debug section shows "Unknown", with the count of shared albums and of photos as hints. The owner reads the setting in Settings.

### 2.5 New in this area

- iOS 26.1: `PHPhotosErrorLimitExceeded` (3307).
- iOS 27: `localIdentifierMappingsForSyncedCloudIdentifiers:` (`forSynced:`). It skips the media content fallback. `stringValue` and `init(stringValue:)` are deprecated.
- Not confirmed: whether the class comment about the content fallback is new in iOS 27. This Mac has no older SDK to compare.

## 3. Open questions for the device test

Only a device test can answer these questions:

- Smart albums: do Favorites, Recents and other smart albums get a cloud ID, and does it resolve on the other device? Is the local ID of a smart album the same on each device? (T4)
- Shared albums: does a shared album get a cloud ID, and does it resolve? (T5)
- iCloud Photos off: does an album get a cloud ID, and does it resolve on a device with iCloud Photos on? (T10)
- Limited photo access: does the mapping work for items outside the selection? Does it give an access error or `3201`? (T8)
- A deleted photo: what error comes back while the photo is in Recently Deleted, and after the permanent delete? (T7)
- A renamed album: does the cloud ID stay the same? (T6)
- Speed: how long does a batch take, cold and warm, with many items? (T1, T9)
- New album sync delay: how soon after a new album shows on device B does its cloud ID resolve there? (T2)

## 4. Device test plan

### 4.1 Setup

1. Use two iPhones, A and B, with iOS 26 or later. Write down the iOS version of each.
2. Sign in to the same Apple Account on A and B.
3. On A and B, turn on iCloud Photos: Settings > [your name] > iCloud > Photos > Sync this iPhone. Wait until the Photos app shows the same library on both.
4. On A and B, turn on Shared Albums: Settings > Apps > Photos > Shared Albums. T5 needs it.
5. Install the app on each device from branch `claude/photo-cloud-identifier-spike`. Open `Glisten.xcworkspace`, choose the Glisten scheme, choose the device, and choose Product > Run. A plain Debug build has the debug menu.
   - A TestFlight build also works, when the Xcode Cloud workflow sets `GLISTEN_DEBUG_MENU=YES`. The section is in the same `DEBUG_MENU` code. Do not ship that build to the App Store.
6. On each device, give Glisten Full Access to photos. The section asks for access if it is not determined.
7. On A, make a test profile, for example "Spike". Leave its album empty for now.
8. Open the debug menu with a two-finger triple tap. On each device, check that the iCloud Sync section shows "Running".
9. Open the section: debug menu > Photo Cloud IDs. The screen runs a report when it opens.

### 4.2 How to copy a report

1. Choose the test case in "Test Case".
2. Tap "Copy Report".
3. Paste the text into one note or message, below a label line, for example `T2 A`.
4. To move a report from one device to the other, use Universal Clipboard, Notes, or Messages.

To resolve the cloud IDs of the other device, paste its whole report into "Resolve Cloud ID", then tap "Resolve Cloud IDs". The screen reads each `cloud:` line of the report. "Run Again" starts a new report and clears the albums, the speed test and the resolve results.

### 4.3 Test cases

Do the test cases in this order. T10 changes the iCloud Photos setting, so it is last.

**T1 Baseline**

1. On A, tap "Run Again", then "List All Albums". Copy the report as `T1 A run 1`.
2. On A, tap "Run Again", then "List All Albums" again. Copy the report as `T1 A run 2`.
3. On B, do steps 1 and 2. Copy as `T1 B run 1` and `T1 B run 2`.

**T2 New user album**

1. On A, in the Photos app, make an album "Spike T2" with 3 photos.
2. Wait until "Spike T2" shows in the Photos app on B. Write down the wait time.
3. On A, tap "Run Again", then "List All Albums". Copy as `T2 A`.
4. On B, paste the `T2 A` report into "Resolve Cloud ID", and tap "Resolve Cloud IDs". Tap "List All Albums". Copy as `T2 B`.
5. On A, paste the `T2 B` report into "Resolve Cloud ID", and tap "Resolve Cloud IDs". Copy as `T2 A resolve`.

**T3 Profile album on both devices**

1. On A, edit the "Spike" profile, and choose the album "Spike T2".
2. On A, brush 2 times with the "Spike" profile. Set the brush duration to 5s in the debug menu first.
3. On A and B, tap "Sync Now" in the debug menu. Wait until the profile on B shows the 2 events.
4. On A, open Photo Cloud IDs, tap "Run Again", and copy as `T3 A`.
5. On B, open Photo Cloud IDs and tap "Run Again". B shows the local IDs of A, so expect "not found on this device".
6. On B, paste the `T3 A` report into "Resolve Cloud ID", and tap "Resolve Cloud IDs". Copy as `T3 B`.

**T4 Smart albums**

1. On A, mark 2 photos as Favorites. Wait until they show as Favorites on B.
2. On A, tap "Run Again", then "List All Albums". Copy as `T4 A`.
3. On B, paste the `T4 A` report, tap "Resolve Cloud IDs", then "List All Albums". Copy as `T4 B`.

**T5 Shared album**

1. On A, in the Photos app, make a shared album "Spike T5" with 2 photos.
2. Wait until "Spike T5" shows on B.
3. On A, tap "Run Again", then "List All Albums". Copy as `T5 A`.
4. On B, paste the `T5 A` report, tap "Resolve Cloud IDs", then "List All Albums". Copy as `T5 B`.

**T6 Renamed album**

1. On A, rename the album "Spike T2" to "Spike T6". Wait until the new name shows on B.
2. On A, tap "Run Again", then "List All Albums". Copy as `T6 A`.
3. On B, paste the `T2 A` report, the old one, and tap "Resolve Cloud IDs". Tap "List All Albums". Copy as `T6 B`.

**T7 Deleted photo**

1. In the `T3 A` report, find "Event 1" of the "Spike" profile. Its `item:` line shows the creation date of the photo.
2. On A, in the Photos app, delete that photo. It goes to Recently Deleted.
3. Wait 2 minutes. On A, tap "Run Again". Copy as `T7 A recently deleted`.
4. On B, paste the `T3 A` report, and tap "Resolve Cloud IDs". Copy as `T7 B recently deleted`.
5. On A, delete the photo from Recently Deleted. This delete is permanent.
6. Wait 2 minutes. Do steps 3 and 4 again. Copy as `T7 A purged` and `T7 B purged`.

**T8 Limited photo access**

1. On B, go to Settings > Apps > Glisten > Photos. Choose Limited Access, and select only 1 photo of "Spike T6".
2. On B, open Photo Cloud IDs, and tap "Run Again" and "List All Albums".
3. On B, paste the `T3 A` report, and tap "Resolve Cloud IDs". Copy as `T8 B`.
4. On B, set the photo access back to Full Access.

**T9 Speed**

1. On A, tap "Speed Test" 2 times. Copy as `T9 A`. The first time is cold, the second time is warm.
2. On B, do step 1. Copy as `T9 B`.
3. Write down the number of photos in the library of each device. The report shows "Photos visible to the app".

**T10 iCloud Photos off**

Caution: when you turn off iCloud Photos, iOS can remove photos that are only in iCloud from the device. If iOS asks, choose to download the photos. Use the device with the smaller library, or skip this test case.

1. On B, turn off iCloud Photos. Wait until the setting is off.
2. On B, open Photo Cloud IDs, and tap "Run Again" and "List All Albums".
3. On B, paste the `T3 A` report, and tap "Resolve Cloud IDs". Copy as `T10 B`.
4. On A, paste the `T10 B` report, and tap "Resolve Cloud IDs". Copy as `T10 A`.
5. On B, turn on iCloud Photos again.

### 4.4 What to paste back

Paste each report under its label, in this order:

```
T1 A run 1, T1 A run 2, T1 B run 1, T1 B run 2
T2 A, T2 B, T2 A resolve, and the wait time of step 2
T3 A, T3 B
T4 A, T4 B
T5 A, T5 B
T6 A, T6 B
T7 A recently deleted, T7 B recently deleted, T7 A purged, T7 B purged
T8 B
T9 A, T9 B, and the photo count of each device
T10 B, T10 A, or "skipped"
```

Each report starts with the test case, the device model, the iOS version, the time, the photo access, and the timing of each batch. Also write down anything that looks wrong on the screen.

## 5. First design recommendation

Overall confidence: medium. The SDK facts support the design. The device test must confirm V1 to V5.

### 5.1 Where to store the cloud ID

Add new nullable TEXT columns: `profiles.selectedAlbumCloudIdentifier` and `brushingEvents.photoCloudIdentifier`. Store `archivalStringValue`.

Confidence: high.

- A nullable added column obeys the sync schema rules.
- Older app versions keep reading the local ID columns, and ignore the new columns.
- A prefix in the old column breaks older versions. They read the prefix as an ID that is not found, so the album message shows on each old device. A prefix also mixes two kinds of value in one column.
- Keep writing the local ID column as now, so older versions on the same device keep working.
- `ExportV2` is frozen and does not carry the new columns. A backup package carries them. Decide in #96 if the JSON export needs a version 3.

### 5.2 Read and write on each device

Confidence: medium. T2, T3 and T9 must confirm it.

- On a save, write the local ID and the cloud ID. Get the cloud ID with one batch call. If the mapping fails, write NULL to the cloud column.
- On a read, first try the local ID. If it does not resolve on this device and a cloud ID is present, convert the cloud ID with one batch call.
- Keep the result in a cache on this device only, for example in memory or in the key-value store, keyed by the cloud ID. Do not write it back to the synced local ID column. A write back changes a synced value on each device in turn, and makes sync traffic with no real change.
- For the album list and the photo history, convert all IDs in one batch, not one at a time.
- For the no-repeat rule, compare photos by cloud ID when it is present, and by local ID when it is not.
- On iOS 27, consider `localIdentifierMappings(forSynced:)` for event photos, to skip the content match. Treat `3202` as not found, or take the first match. T7 and T10 show if this matters.

### 5.3 Fallback for each device

Keep the current fallback: when neither ID resolves, show "Choose <name>'s album on this iPhone". Never clear a stored ID.

Confidence: medium.

- Build the per-device table of option 2 in #96 only if T10 or T5 shows that many real albums have no cloud ID.
- If the test shows that smart album local IDs are the same on each device, a smart album needs no cloud ID. (T4)

### 5.4 Migration of the existing local IDs

Add no data migration in SQL. A migration cannot call Photos, and the call can be slow.

Confidence: medium high.

- Add a one-time backfill in the app, after photo access is known and after the first sync fetch.
- Each device finds the rows where the cloud column is NULL and the local ID resolves on this device.
- It converts them in one batch, then writes only the cloud column with `find(id).update`.
- A device skips rows whose local ID does not resolve. The device that made the row fills it later.
- The backfill can run again with no harm, because it only fills NULL values.
- Old events from a device that is gone keep no cloud ID. They keep the current behavior.

### 5.5 What the device test must confirm

- V1 and V2: albums and photos resolve across devices. Without these, the option does not work.
- V3 and V4: the cloud ID is stable. Without these, the stored value is not reliable.
- V5: the speed. If it is slow, the design needs a stronger cache and a background backfill.
- T4, T5, T8 and T10: the size of the fallback.

## 6. Results of T1, 2026-11-30

Devices: A is an iPhone with iOS 27.2.1. B is an iPad with iPadOS 26.5. Both have full photo access and the same library size, so iCloud Photos is on for both.

| Album kind | Count on both | Local ID same | Cloud ID same |
|---|---|---|---|
| User album | 38 | 0 | 38 |
| Shared album | 19 | 0 | 19 |
| Smart album | 20 | 20 differ | 0 |

- V1 passes for user and shared albums. The cloud ID text is the same on A and B. Each device maps it back to its own local ID.
- V3 passes. On A, the cloud ID of all 80 albums is the same in run 1 and run 2. All round trips give "(same)".
- V5 passes for small batches. One batch of 80 albums takes 5 to 24 ms. The 500 photo batch is not measured.
- N1, N2 and N3 do not occur.
- The synced only API is not on B, because it needs iOS 27. The plain API works on iPadOS 26.5.

Facts for the design:

- A smart album has no cloud ID. Its cloud ID text is its local ID, which is different on each device. Store a smart album by its subtype.
- Two smart albums show only on A. Store the subtype, and show "not on this device" when a device does not have it.
- One shared album has a cloud ID with the prefix `FS-`. B cannot map this ID back to a local ID, but A can. Treat it as a fallback case. T5 can tell more.
- The current data shows the defect of #96. B cannot find 18 of the 19 stored local IDs, with `3201`. The 1 that B finds was picked on B, and A cannot find it.
- A photo cloud ID has a third part after the local ID part. This part looks like a content hash.

## 7. Results of the cross-device resolve, 2026-11-30

B resolves the 94 cloud IDs from the A report in one batch of 47 ms.

| Kind | Sent from A | Resolve on B | Result |
|---|---|---|---|
| Event photo | 14 | 14 | Same creation date as on A |
| User album | 38 | 38 | Same title |
| Shared album | 19 | 18 | The `FS-` album gives `3201` |
| Smart album | 22 | 0 | Each gives `3201` |

- V2 passes. Each photo resolves to a different local ID on B, with the same creation date as on A.
- N2 does not occur. No cloud ID resolves to a different item. Each failure is a clean `3201`.
- The option is viable for user albums, shared albums and photos.

Not known yet:

- V4, rename. T7, delete. T8, limited access. T10, iCloud Photos off.
- The 500 photo batch. The measured rate is about 0.5 ms for each ID, so 500 IDs take about 250 ms.
