# Latest update: 1.2.3

See UPDATE-1.2.3.md for the photo-picker compiler fix and installation steps.

# Latest update: 1.2.2

See `UPDATE-1.2.2.md` for the Lock Screen last-tap indicator and update instructions.

# Latest update: 1.2.1

See `UPDATE-1.2.1.md` for the new last-tap indicator and installation steps.

# PurlBloom 1.2

A native iPhone knitting companion, updated from your feedback. Open **START-HERE.html** for installation. If you already have the app, read **UPDATE-1.2.md** first: keep the same bundle identifier and signing Team, and export a backup before updating.

## New in 1.2

Home greeting and bottom navigation; searchable pattern shelf; yarn stash; central working counter with one project timer; PDF/image file import and interactive crop; assisted grid/symbol/colour detection; weekly time/row statistics; optional Sunday notification; Lock Screen timer rendering/update changes and compatibility mode.

Read **UPDATE-1.2.md** for the feature walkthrough, chart recognition limits, bug verification steps, TestFlight and wireless Xcode instructions. Core tests pass; native Xcode/device validation remains outstanding.

## Included

- Multiple independent counters, optional goals, reordering and editable counts.
- Saved knitting timer with pause/resume and correction of total time.
- Interactive Lock Screen Live Activity, including row-note display.
- PDF extraction/OCR and structured pattern stages that preserve wording across pages, with separate reference text and editable source-linked instructions.
- Sweater, cardigan, scarf, beanie, sock, mitten, shawl, blanket, toy and other project icons.
- Baby pink buttons/backgrounds and wide photo covers, with camera and Photos input.
- Chart studio: imported chart image/PDF page, crop alignment, row/cell highlighting, repeating charts, editable stitch/colour grid and legend, right-/wrong-side instructions, and symbol-by-symbol traversal.
- One-off or repeating notes triggered by counter increases, with persisted foreground pop-ups.
- Current/best knitting streaks and manual logging of today.
- Finished-project enjoyment/difficulty ratings, make-again choice and reflection notes.
- Backups containing project data, the pattern shelf, yarn stash, activity history, PDFs and images; version 1 and 2 backups remain importable.

## Requirements and boundaries

Native installation uses a Mac and Xcode; iOS 17+ is the deployment target. No external packages, server, App Group, account or API key are required by the app. The optional `Package.swift` only runs the portable core tests and is not the iPhone app target.

The PDF organiser is not an AI knitting interpreter. Pattern-specific size/shaping/repeat decisions require review. Chart scanning groups visual matches into a draft grid. The user confirms grid dimensions and labels each detected group from the actual pattern legend. Complex merged cells, distorted images and missing rows require manual adaptation. Row highlighting also works without a transcribed grid. Photos and project data remain local; export backups for recovery/transfer.

Counters and timer are saved while the app sleeps. A powered-off phone cannot accept controls. A timer left running counts wall-clock time away, which can be corrected. Live Activities remain subject to Apple's time limits and dismissal behaviour. Free Personal Team installations need periodic renewal, normally after seven days.

## Validation

Core Swift compilation and automated tests are run separately from the iPhone app. See `TESTING.md` for the exact verified scope. The full iOS build, UI rendering, camera/Photos flow and physical Lock Screen testing still require Xcode and an iPhone.

## Files

| Path | Purpose |
|---|---|
| `PurlBloom.xcodeproj` | Open this in Xcode to build/install |
| `Config.xcconfig` | Base bundle identifier; preserve your existing value when updating |
| `App/` | SwiftUI views, persistence, media, PDF and Live Activity updates |
| `Core/` | Shared models, guide organiser, chart traversal and streak logic |
| `Shared/`, `LiveActivity/` | Interactive Lock Screen extension |
| `Tests/`, `Package.swift` | Portable core tests and Xcode test sources |
| `UPDATE-1.2.md` | Feedback changes, safe update steps and feature instructions |
| `INSTALLATION.md`, `START-HERE.html` | Full beginner walkthrough |
| `DEVELOPMENT.md`, `TESTING.md` | Architecture and verification notes |

Apple references: [Xcode](https://developer.apple.com/support/xcode/), [developer account limits](https://developer.apple.com/help/account/basics/about-your-developer-account/), [Live Activities](https://developer.apple.com/documentation/activitykit/displaying-live-data-with-live-activities), [Photos picker](https://developer.apple.com/documentation/photokit/bringing-photos-picker-to-your-swiftui-app).
