# PurlBloom 1.1 — historical release notes

These describe version 1.1. For the current app, use `UPDATE-1.2.md`; its assisted chart scanner and new navigation supersede the manual-only chart instructions below.

This update adds the eight requested improvements. The iPhone app still targets iOS 17 and later and uses local storage. No account, server or AI API key is needed inside the app.

## Install the update without starting over

1. In the currently installed app, return to the project list and choose **… → Export backup**. Save the file somewhere you can find again.
2. In your **old Xcode project**, open `Config.xcconfig` and copy the exact `PB_BUNDLE_ID` you used. Note the signing Team selected for both targets.
3. Unzip the updated download into a **separate folder**. Keep your old source folder for reference.
4. Open the new folder's `PurlBloom.xcodeproj`. Put your existing `PB_BUNDLE_ID` into its `Config.xcconfig`. **Do not invent a new identifier for an update.** Select your existing Team for both `PurlBloom` and `PurlBloomLiveActivity`.
5. Connect the same iPhone, choose the **PurlBloom** scheme and that phone, and click **Run ▶**. Install over the existing app; do not delete it first.
6. Stop the debugger and reopen PurlBloom from the iPhone Home Screen. Check your project counts and timer totals. The new models accept the old saved data and old exported backups. New fields start empty/defaulted.
7. Open an existing pattern and choose **Rebuild guide as pattern stages** if you want to apply the new organiser. Existing guide edits are not automatically replaced. One copy of the previous steps is kept for restoration.
8. Export a fresh backup after trying the new features. New backups also include cover photos, chart images/grids, reminders, streak history and reviews.

This version saves schema 2. The old app does not understand the new schema, so keep the pre-update backup if you want to return to version 1.0. Keep the same app identity and Team when renewing a free installation.

## What changed and where to find it

| Your feedback | What the update provides | Where to use it |
|---|---|---|
| Random guide sections and headings becoming whole steps | Section-aware stages, concise titles, joined wrapped lines, continuation across pages, separate reference text, and source-page lists | Project → Pattern & guide → Rebuild guide as pattern stages |
| Project icons | Custom outline icons for sweater, cardigan, scarf, beanie, socks, mittens, shawl, blanket, toy and other projects | New project, or project cover → Cover & icon |
| Lighter baby pink | Baby pink buttons and backgrounds with darker readable text; updated app icon and Lock Screen background | Throughout the app |
| Notion-style project covers | Wide photo cover, camera capture or Photos selection, and thumbnails in the project list | Project → Cover & icon |
| Stitch-by-stitch chart guide and current-row highlighting | Image overlay, editable lace/colourwork grid, symbol legend, current row/cell highlighting, side-aware reading, repeat tracking and symbol instructions | Project → Chart studio |
| Row-specific pop-up notes | One-off and repeating reminders attached to each counter; persisted pop-ups and a Lock Screen note | Counter → Row reminders |
| Knitting streak | Current streak, best streak, total logged knitting days and a manual “I knitted today” button | Main project list |
| Rate finished projects | Enjoyment hearts, difficulty, make-again choice, notes and a finished flag | Project → Rate this project / Your project reflections |

## A guide that follows the pattern's structure

The old organiser split at blank lines and instruction starts. The new organiser keeps a recognised section, such as Body, Sleeves or Finishing, together. A heading becomes the stage title and never becomes a task on its own. Wrapped text continues across page boundaries, while row instructions and their following repeats remain together. Materials, sizing, abbreviations and other reference text are available in a separate disclosure section.

Use **Rebuild guide as pattern stages** for an existing PDF. This replaces its current steps and completion marks after confirmation, while retaining a copy under **Restore guide from before last rebuild**. You can use **Join with next stage** to combine stages, or Read / edit and Add a step to adjust them yourself.

This is still a conservative organiser, not an AI that understands every pattern. It preserves the wording and size alternatives. It does not infer absent instructions, select a size, calculate shaping, or reinterpret “at the same time.” Column order and OCR can still need correction. No example of the specific troublesome PDF was supplied, so that document's exact grouping has not been validated.

## Make a 20-row chart repeat

1. Open a project → **Chart studio → Add chart**.
2. Enter the repeat's row and column counts. For a 20-row repeat, use 20 rows. Row 1 is at the bottom.
3. Choose the reading direction: every row right-to-left for working in the round, or alternating directions for flat knitting. Create the chart and open it.
4. Expand **Chart image**. Choose an existing photo, take a photo, or use a page of the project's imported PDF.
5. Open **Edit grid & legend**. If using an image, find **Align the grid to your photo**. Reduce Width/Height first, then adjust Left/Top until the border surrounds only the chart's stitch cells, excluding row numbers, margins and legend. A straight screenshot or PDF page aligns best.
6. For row highlighting alone, save and return. Use **Next row** as you work. The highlighted row advances and wraps from row 20 to row 1; Repeat increases to 2.
7. For symbol-by-symbol instructions, open the editor again. Choose a symbol from the palette, then tap the corresponding cells. **Fill this row** and **Fill all cells** help with repeated backgrounds. Choose Erase to return cells to unknown.
8. Edit the legend so each symbol or colour has the meaning stated in your own pattern. Add custom symbols/colours as needed. Enter wrong-side instructions for flat knitting. Presets are starting examples, not a claim about your pattern.
9. Set **First row is a right-side row** as needed. Leave **Repeat after the last row** enabled for a repeating chart. Turn it off for a chart worked once.
10. Save. The guide shows the current symbol's instruction. **Next symbol** marks that symbol worked and advances; completing the last active symbol advances the row. **Previous row** lets you go back. Tap a cell to jump to a position. Chart progress is independent of the ordinary row counters.

A “stitch” in a chart can represent a multi-stitch operation such as a decrease or cable, so the button is labelled **Next symbol**. Cells marked **No stitch** are skipped. Unknown cells or missing wrong-side instructions stop symbol advancement until you fill them in; Next row still works for manual row tracking.

**Images are not automatically transcribed into stitch symbols.** The app tracks the image immediately; the accurate symbol-by-symbol guide comes from the grid and legend you enter. Replacing an image retains existing mappings, so check they still match. Saving edits resets the symbol position on the selected row. Charts support up to 100 rows × 100 columns.

For a quick practice: create a 20 × 4 chart, fill every cell with K, save, and advance through the first row. The next flat-knitting row should read left-to-right and show the legend's wrong-side instruction. Jump to row 20 and advance to verify the repeat returns to row 1.

## Add a reminder to a counter

Open **Row reminders** below the counter, then **Add row reminder**. Enter a first row and your note. Leave Repeat every blank for a one-time note, or enter an interval. First row 20 and repeat every 20 triggers at counts 20, 40, 60 and so on.

The note triggers when **+** makes the counter equal the reminder's number. If you use your counter for completed rows and want a note before beginning row 12, place it at count 11. The app does not guess whether a counter represents the current or completed row. Editing a count directly or decrementing does not trigger a note. Counting up to that number again does trigger it again.

In the foreground, notes appear in a pop-up. On the Lock Screen, the latest project note appears on the Live Activity and remains saved for when you reopen the app. The small dismiss button on the Live Activity clears that project's pending notes. This does not schedule notification banners or require notification permission.

## Personalise and reflect

**Cover & icon** on the project cover opens the icon picker and photo controls. Photos stay in the app's local storage and are included in exported backups. Camera permission is requested only when you choose Take photo. You can remove or replace a cover at any time. Covers use a centred landscape crop.

**Rate this project** offers 1–5 enjoyment hearts, 1–5 difficulty, Yes/Maybe/No for making it again, and notes for next time. Turn on Project is finished and save to pause its timer and display a Finished badge. Reopen the reflections page and turn that flag off to reopen the project.

## How streaks count

A counter increase, chart advance, timer start/resume, or the explicit **I knitted today** button records the local calendar day. Repeated actions on one day still count once. A streak remains active when you knitted yesterday but have not knitted yet today; it breaks after a full missed day. Best streak and total recorded days remain available.

The timer running unattended does not add days on its own. Older app data does not contain a day-by-day history, so past streaks cannot be reconstructed. Logging starts with this update. You can record today manually if you knitted without opening the app.

## Validation and first device check

The exact core models and logic compile with Swift 6.0.3 in Swift 5 package mode, and the included automated suite covers migration, guide grouping, chart traversal, reminders, streaks, counters, timing and backup serialization. The iOS source also passes a Swift compiler syntax parse. See `TESTING.md` for the current test count and results.

The full app has **not** been built against Apple's iOS SDK in this environment. Camera/Photos permissions, actual SwiftUI layouts, native persistence and Lock Screen interactions still need checking in Xcode and on the intended iPhone. If Xcode reports an error, send its first red error with the Xcode and iOS versions.
