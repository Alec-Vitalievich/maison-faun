# Working on PurlBloom 2.0

The app and Live Activity share Swift sources from Core and Shared. The Xcode scheme is PurlBloom. The Swift package builds only the portable core and its unit tests. There are no third-party runtime dependencies. Keep new core dependencies in both Xcode targets and add any tests to PurlBloomTests.

## From scan to row

- App/PatternSetup.swift stages a PDF or converts image captures to temporary PDF pages. App/PDFScanner.swift renders pages one by one, extracts PDF text and uses Vision for scans and positioned captions.
- Core/GridFinder.swift looks for intersecting runs with regular spacing and reports possible extensions beyond the candidate box. Core/PatternPlan.swift scores nearby labels and matches written cues to charts by identifier or name. Core/GuideBuilder.swift groups source text and preserves page references.
- Core/WorkWording.swift reads fabrics, lengths and repeat counts. GuideStep.rowRepeat marks written rows that repeat, openEnded marks a chart with no set number, and repeatProgress supplies the repeat counter. PatternGuide.resize updates sized counts that were not changed by hand.
- Core/Library.swift keeps a checked guide with its SavedPattern and copies it for a new project. Core/Appearance.swift derives every colour from one seed. App views use Font.faun, Font.faunBold and PurlTheme, never a font name or hex value.
- App/ChartAlignment.swift supports corners, pixel adjustment and visual confirmation. App/SectionEditor.swift handles step types, names, chart links and personal targets. The save operation checks all candidates and shares one stored image between charts from the same source page.
- ChartCrop uses fractions of the original upright page from its top left. KnittingChart numbers rows from the bottom. App/ChartWindow.swift displays the crop, row outline and tint in a zoomable view. App/KnittingDesk.swift keeps instructions and controls next to the active chart.
- Core/KnittingProgress.swift owns per-section position. Each linked section has its own rowsWorked. The chart cursor is derived from that count and its repeat limit. Counter taps use countFromControl. Guide row changes use workRow. Use only one of these for any given tap.

## Changing how patterns are read

- Raise GuideBuilder.version whenever GuideBuilder, PatternPlan or WorkWording would give an existing pattern different sections. Saved guides older than that version offer **Update instructions** on the knitting desk. PatternGuide.improved returns nil when nothing would change, so nobody is asked for no reason.
- PatternGuide.rebuilt keeps your place. A new section found before one you have not started comes first, so missed ribbing is shown before the chart.
- A change to how pages are drawn or cropped must also carry saved charts over. AppStore.repairCharts and ChartPlacement do this for charts saved before 2.6.1.
- Before a release, install the previous version, add a pattern with a chart, knit some rows and update over it.

## Data and timing

App/AppStore.swift writes local state under Application Support/PurlBloom. Progress fields added to existing models are optional, so older saves decode with their original counts. The backup envelope remains PurlBloom-3. Restore also accepts versions 1 and 2. A backup includes PDF and image payloads. Do not use a previous app build to edit a 2.0 workspace, as it could discard newer optional fields.

The timer uses a saved start timestamp. Pauses and project switches close sessions during the state commit. Editing a session changes accumulated time by the duration difference. Row events remain separate. Core/ActivityReport.swift allocates elapsed seconds across calendar boundaries with project filters. KnittingPace in the same file derives rows per hour from saved row events and sessions. It stores nothing. Core/YarnCheck.swift estimates yarn use from the optional weighings on a project, kept in the order they were added. AppStore marks the last weighing when a commit sets its counter back. The activity calendar and self-reported streaks have distinct sources.

The Story view renders at 360 × 640 points with scale 3. Only a user action writes to Photos, exports to the share sheet or copies a PNG to the clipboard. The app keeps the original pattern on device.

## Further validation

Read [TESTING.md](TESTING.md) for the test matrix. The SwiftUI views, camera, Apple Vision, native PDF renderer, WidgetKit and Photos integration require Apple SDKs for a complete build and device validation.
