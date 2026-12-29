# Maison Faun verification

Run `swift test` and `swift test -c release` for the portable tests. Use the PurlBloom scheme in Xcode for the iOS tests and the steps below for device checks.

## Backup, row and chart regression checks

Use a spare installation and a disposable Files folder. Keep a separate export of anything you need.

1. Choose a folder in Projects → Automatic backups. Tap **Back up now** twice with unchanged data and a paused timer. There should be one copy. Replace that file in Files with a short test file of the same name. Back up again and confirm the test file survives and the new copy restores.
2. Choose an independent counter on a project with a linked guide. Start the timer, export a backup and check that the timer is still running. Restore the export on the spare installation. Check the selection, row, PDF, pictures and one closed session. A backup with a file missing that it does not list must leave the current projects and charts intact. One that lists its missing files must restore everything else.
3. With VoiceOver, undo a row with a note from the Lock Screen. The reversed note should disappear. Complete the section and confirm it needs to be reopened before a further undo. Pause and resume the timer, and compare total time on the desk and project page.
4. Try the Blossom Sampler below, a chart missing an outer column and a pattern with separate flat and circular sections. Check suggested directions and any edge or direction warnings against the original before accepting them.

## Earlier verification for Maison Faun 2.2

The 77 portable tests include a multi-size scan, reversible filtering, saved selections, linked row changes and Live Activity text. On iPhone, check the home title and long card names with larger text. Verify the size picker in a new import and an existing project. Compare the pattern with its Lock Screen cue, change size without advancing and confirm the original text in Edit section.

## Earlier verification for 2.1

## Checks completed outside Xcode

- Swift 6.0.3 on Linux ran all 70 portable XCTest cases in debug and release mode. See [the test log](Tests/Core-Test-Results.txt). Run `swift test` from this folder to repeat the portable suite.
- Tests cover multi-grid geometry, nearby captions, instructions before and after a chart, repeat direction, multiple sizes, cast-on arithmetic, undo, counter linking, day and month boundaries, Adelaide daylight saving, project filters, session corrections and existing 1.x behaviour.

## Earlier checks from version 2.0

- The detector found the complete 17 × 4 and 12 × 4 grids on a supplied reference image and flagged a clipped grid as incomplete. A separate run used rendered pixels and extracted text from the bundled PDF and checked both chart sizes, both names, five steps and the 24-stitch cast-on. Those runs used external PDF rendering and text extraction. They do not validate Vision or PDFKit.
- A storage smoke test created a synthetic backup with 1.2.3 source and restored it using the updated store. It checked counters, chart position, pattern references, stored time, session history and yarn links. It also saved a new two-chart project, paused and deleted a timer entry, exported and restored a backup and checked the row count. This test substituted the image codec, UI publishing and Live Activity bridge.
- Project checks cover Xcode source and resource membership, the shared scheme, plist syntax, Swift parsing and extension core type checking. The HTML tour passed interaction and overflow checks at 320, 390 and 1200 pixels.

## Apple checks still required

The iOS targets have not been compiled, installed or exercised here. On a Mac with Xcode, select the **PurlBloom** scheme and an iPhone simulator. Press **⌘U**. The Xcode test target includes two additional integration tests for the bundled PDF and Story output. A build-only check from this folder is available with

```sh
xcodebuild -project PurlBloom.xcodeproj -scheme PurlBloom -destination 'generic/platform=iOS Simulator' CODE_SIGNING_ALLOWED=NO build-for-testing
```

Use a separate test project for the following checks. Keep a backup of any existing installation.

1. Choose **Home → Scan pattern → Try the Blossom Sampler**. Confirm page 2 and both grids, 12 × 4 and 12 × 8. Try editing a caption and changing the grid by one row, then restore the correct values. Check the total confirmation and original PDF.
2. Check the five sections. Cast on 24 stitches using +10 twice and +1 four times. Leave and reopen the project. Complete four ribbing rows and chart A twice. Chart B should start at the bottom. Check row direction, outline, tint, pinch, double-tap, undo, full screen and relaunch. The total after both charts should be 20 rows.
3. Scan the printed swatch, an upright photo, a text-only PDF and a chart-only image. Test cancelling, missing charts, removing false detections, OCR and manual edits. Review the selected size and all vertical repeats.
4. Test a cover photo, search, status filters and pause/resume. Check that the most recently paused session shows start, end and duration. Edit a session, then delete a test entry and inspect the totals. The knitted rows must remain.
5. Check period totals, project selection and the heart calendar. Try a Story with a photo and the transparent PNG on the clipboard. Check Photos access denied and allowed. Inspect the exported image at 1080 × 1920.
6. On a physical device, use the Lock Screen controls once with the guide link off and again with it on. Check one row per tap and test an undo. Try larger text, dark mode and landscape.
7. Verify backup restore on an isolated installation. The restore command replaces its workspace. Compare the projects, charts, patterns, session records, yarn and photos before and after.
