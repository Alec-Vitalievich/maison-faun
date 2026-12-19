# PurlBloom 1.2 validation

## Verified in this workspace

- Core code compiled with Swift 6.0.3 in the package's Swift 5 compatibility mode.
- **47 XCTest cases passed, zero failures**, using the same Core sources included in the native app.
- Native Swift source passed the Swift compiler's syntax parse and a separate Swift grammar parse.
- Xcode target/file references, app-extension embedding, Info.plists, camera purpose string, asset metadata, shared scheme and archive structure were checked.

The core suite tests old data and backup decoding, round trips for new project fields, heading-only task removal, multi-page guide continuation, materials versus instructions, title bounds, preservation of sizes/repeats, chart direction and no-stitch handling, unknown/wrong-side instruction stops, 20-row and odd-length repeat behaviour, non-repeating completion, malformed chart rejection, repeating notes, atomic counter/note/day transitions, decrement behaviour, stale counter IDs, streak deduplication/gaps, image filename validation, original timer arithmetic and counter bounds.

## New 1.2 checks

The additional suite covers schema-2 migration, preservation of old totals, no reconstruction of historical sessions, persistence of removed shelf entries, project-wide timing across counter switches, session boundaries at Sunday midnight, Adelaide daylight-saving weeks, active-session rollup, opt-in row totals/undo, library/stash backup round trips, unsafe filenames and invalid yarn quantities, grid detection, rejection of missing grids, colour grouping, opposing diagonal symbol separation, cell storage orientation, crop boundaries and malformed/tiny scans.

The included `SamplePatterns/ScanPractice.png` was also decoded and passed through the exact compiled Core scanner: **20 rows, 12 columns, 5 visual groups, 0 unresolved cells**. This verifies the sample, not arbitrary designer charts or the iOS ImageIO crop/import route.

## Still requires a Mac/iPhone

The full app has not been compiled against the Apple iOS SDK here. These are not simulator or UI-test results. SwiftUI layouts, camera and photo access, native file persistence, actual App Intent routing and Lock Screen behaviour need device verification.

1. Open PurlBloom.xcodeproj in a compatible Xcode. Use the PurlBloom scheme.
2. Select an installed iPhone simulator and run **Product > Build** (Command-B), then **Product > Test** (Command-U). Both test files are included in the native test target.
3. For a real phone, select the same bundle identifier and signing Team as the existing installation. Export a backup first, then install over the existing app.
4. Stop the Xcode debugger and reopen the app from its Home Screen icon before testing background behaviour.

| Device check | Expected result |
|---|---|
| Update over version 1.1 | Existing PDFs and chart images appear on the shelf once; removed shelf entries stay removed; old totals persist |
| Home / bottom tabs | Greeting follows local time; editable name; each tab opens independently |
| Working counter change | Selected counter moves into the centre; inactive counters at bottom; total project time keeps running |
| Pattern shelf imports | PDF, JPG, PNG, HEIC; thumbnails/search/sort/filter/detail edits; source persists after guide replacement |
| Reuse/remove a pattern | Each project has independent completion; removing a shelf entry does not delete a still-referenced source |
| Yarn stash | Fractional quantities, photo, storage and project link survive relaunch; cancel discards edits |
| Chart importer | Choose a PDF page, move crop corners, use cropped result, inspect orientation and grid alignment |
| Practice chart scan | Detect 20 × 12, label five visual groups, review, save and verify the first/last rows |
| Real designer chart | Compare every group and difficult cell with the original; correct or reject misleading matches |
| Lock Screen regression | Resume before showing card, resume on card, repeated Pause/Resume/+ taps; no persistent spinner |
| Lock Screen compatibility | Simple mode displays a snapshot and retains functioning controls; restarting replaces old activity |
| Weekly totals | Split Sunday/Monday sessions correctly; counter choice controls rows; deleting a session updates totals |
| Sunday reminder | Opt-in permission, scheduled Sunday 19:00 local, disable removes request, tapping opens app |
| Full backup round trip | Includes unassigned patterns, yarn photos/quantities, sessions, preferences and all previous project data |
| Update over version 1.0 | Existing counters, times, PDFs and notes remain; new features start with defaults |
| Rebuild an old guide | Confirmation appears; headings are labels, references separate, previous steps restorable |
| Try the actual troublesome PDF | Compare all instructions, sizing/repeats and page order; this specific document has not been supplied for testing |
| Select each project icon | Selection persists in both list/page as applicable |
| Choose a photo, take a photo, deny camera permission | Cover persists; camera request has an explanation; denial gives a usable error |
| Replace/remove a cover | Correct image is shown; another project's image remains intact |
| Enable dark appearance and large text | Buttons, counters and text remain readable and usable |
| Create a 20-row chart and advance past row 20 | Row 1 of repeat 2 is highlighted |
| Import chart from photo and PDF page | Grid can be aligned to cells; horizontal/vertical scrolling still works |
| Fill a grid and edit custom colour/stitch instructions | Saved legend drives the displayed instructions; wrong-side meanings are respected |
| Set an unknown or no-stitch cell | Unknown instructions block Next symbol; no-stitch cells are skipped |
| Tap a cell, go back a row and reopen the app | Selected progress persists without changing ordinary counters |
| Add a row-3 note and count 0 → 3 | A pop-up appears at 3, with count/day/note saved together |
| Add row 20, repeat every 20 | Notes trigger at 20, 40, 60…; decrement/manual count editing does not trigger |
| Reach a note through Lock Screen + | Note is visible on the card and queued for return to the app |
| Dismiss a Lock Screen note | That project's pending notes clear without clearing other projects' notes |
| Use counters/chart/timer repeatedly in one day | Streak records one local day, not one day per action |
| Leave a timer running overnight | No unattended knitting days are fabricated; use an action/manual Today button when knitting resumes |
| Save a finished-project review and reopen it | Ratings/notes persist, timer pauses on finish, finished flag can be removed |
| Export/restore backup with cover and chart | Images, grid, current position, legend, ratings, notes and streak return; timers restore paused |
| Restore an old backup | No new fields are required; old projects load |
| Import a malformed backup | Existing data remains intact and an error appears |
| Show a Live Activity after relaunch/reboot | Unlock once, open project and show it again; no indefinite activity lifetime is assumed |

On a Mac or Linux with Swift installed, portable tests can also be run from this directory:

```sh
swift test
```

For a native simulator build from Terminal:

```sh
xcodebuild -project PurlBloom.xcodeproj -scheme PurlBloom \
  -sdk iphonesimulator -destination 'generic/platform=iOS Simulator' \
  CODE_SIGNING_ALLOWED=NO build
```

If Xcode reports an error, record the first red error and the Xcode/iOS versions. The package should not be described as a signed or device-tested binary.
