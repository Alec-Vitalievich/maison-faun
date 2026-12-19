# PurlBloom 1.2 — development notes

## Targets

Native targets remain PurlBloom, PurlBloomLiveActivity and PurlBloomTests, in Swift 5 language mode with iOS 17 deployment. All Core types referenced by Models.swift belong to both app and extension targets. App views/importers belong only to the main app; Shared intents are compiled in both, with WIDGET_EXTENSION excluding access to the app store from the extension. LiveActivityIntent performs mutations in the containing app process. No App Group or server is required.

Package.swift compiles the exact Foundation-only Core sources and tests on Linux/macOS. It is a verification target, not an iPhone app installer. Apple-only APIs still require the native Xcode build.

## State, media and migration

AppStore is MainActor-isolated and saves atomically before publishing. AppData validates schemas 1–3; new writes and exports use schema 3 / PurlBloom-3. New fields on old Codable types are optional. Existing project/counter/guide IDs and lifetime totals are preserved.

The first pre-v3 migration copies references to currently attached PDFs/chart images into the pattern shelf and anchors new statistics at the migration time. Later launches do not recreate deliberately removed shelf entries. PDFs that old versions previously deleted cannot be recovered from current state. A pre-v3 running timer's old elapsed time is retained, but only its time after migration contributes to dated statistics.

Patterns are immutable file references with editable metadata and a reusable guide template. Project copies have independent completion/size notes. Replacing a project PDF archives the previous source if needed. Reference-aware cleanup considers all projects, library entries and stash photos. Deleting a project clears its queued reminders and yarn links while retaining the pattern shelf and historical activity. Restore stages uniquely named PDFs/images, remaps every reference, commits once and only then deletes unreferenced old files. Backup snapshots close active statistics sessions and pause timers without pausing the live store.

Application Support/PurlBloom contains projects.json, Patterns/*.pdf and Media/*.jpg. ImageIO normalizes orientation and downsamples images to at most 3000 pixels. Storage protection permits access after the first device unlock. The app never sends patterns or photos to a server.

## Timer and row history

A clock belongs to a project, not a counter. Switching selectedCounterID never touches it. Starting another project's timer pauses previous timers. commit() compares old/new clocks through reconcileTimers; stopping, resetting, switching or finishing a project closes its statistics session exactly once. An active session is included only at summary-read time until closed.

Weekly sums intersect each session with local Monday–Sunday calendar intervals, using actual date boundaries through daylight-saving changes. Recording begins at statisticsSince. The row event log records actual +/- counter transitions only for enabled row counters. The first counter is enabled on migration/creation; others default off. Direct value edits are excluded. Chart row advances can separately be enabled; the default is off to avoid duplicate counts.

Streak days remain action-based rather than inferred from an unattended timer. A Sunday 19:00 local UNCalendarNotificationTrigger is opt-in and contains an invitation to view Progress. It does not fabricate a background-computed report. App startup/preference changes reconcile the request only when permission is already granted; Settings requests authorization when the person enables it.

Session-history edits affect weekly summaries. Manual correction of a project's lifetime total is separate, since a lifetime correction gives no information about which past date should change.

## Chart image recognition

ChartRaster is upright row-major RGBA. ChartRecognition is pure Swift, with no external model or API. The importer selects PDF pages or iOS-decodable raster images, then physically crops a reference image. Fine non-destructive ChartCrop alignment is still available. File/photo chart imports also retain the source in the pattern shelf.

Grid detection projects dark pixels onto the axes, finds strong peaks and selects regular line sequences. It returns a proposed rectangle and dimensions only when both axes provide a plausible lattice. The user checks the result; perspective correction, missing rows and merged/cable cells are not inferred.

Cell grouping ignores grid borders, compares 16×16 interior samples, and uses either representative RGB colours or a binary symbol mask with symmetric one-pixel-neighbourhood matching. The latter tolerates raster sampling phase without confusing opposing diagonals in the regression fixture. A tolerance controls matching; close competing matches remain unassigned, and there is a 64-group limit. These are visual groups, not semantic knitting predictions. Each group starts with empty instructions and a representative cell thumbnail.

Users label groups against the original legend, set RS/WS meanings and no-stitch behaviour, and confirm the reviewed draft. Saving replaces the grid and resets traversal; cancelling leaves the stored chart unchanged. Unlabelled symbols cannot advance as instructions. Replacing a chart image marks it unreviewed and blocks symbol instructions until it is reviewed in the editor/scanner. Manual row highlighting remains available. The existing bottom-first cell storage, side-aware traversal, repeats and no-stitch rules are retained.

The sample chart is a deliberately simple diagnostic fixture, not evidence that every designer chart will scan correctly. PNG/JPEG/PDF conversion, cropping gestures and real chart quality remain device-test cases.

## Lock Screen changes

The running timer uses a finite count-up interval, fixed width/height and clipping, instead of an unconstrained dynamic timer text. Content includes optional snapshot time and compatibility mode so older activity state remains decodable. Simple mode renders a static formatted total plus an explicit last-tap label while the underlying clock continues normally.

ActivityKit operations and intent refresh waits have two-second continuation gates. Unlike a structured task-group race, this can return even if the service operation fails to finish cooperatively. Refreshes remain coalesced; a generation token prevents a cancelled old worker taking over a restarted activity. show()/hideAll() no longer wait for the refresh worker. Timed-out jobs are cancelled, with an OSLog message for diagnosis.

These changes address two plausible failure paths in the reported spinner symptom. They have not been validated on the affected iPhone; they must not be reported as a confirmed device fix. Test with the debugger stopped, including resume-before-show, resume-on-card, repeated controls and compatibility mode. Native device logs are the next diagnostic input if it persists.

## Other retained features

GuideBuilder v2 retains original wording, groups recognised sections and stores source pages/reference text. It does not select sizes or interpret simultaneous shaping. Explicit rebuilding preserves one previous step list. Counters/row reminders remain atomic, foreground notes are queued, and the activity displays the latest project note. Photo covers, garment icons, baby pink theme, streaks and finished-project reflections remain available.

## Validation boundary

See TESTING.md and Tests/Core-Test-Results.txt for compiled tests and device checks. Syntax parsing and PBX membership validation do not type-check Apple-only frameworks or prove SwiftUI rendering. Xcode Product > Build/Test and a physical iPhone check are still required before relying on this source update.
