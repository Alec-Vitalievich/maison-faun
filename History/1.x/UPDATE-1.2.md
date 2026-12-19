# PurlBloom 1.2 — your knitting corner

This update adds Home, Patterns, Stash and Progress tabs, a central working counter, broader chart import and assisted chart scanning. It also revises the Lock Screen timer rendering and update handling to address the reported loading bug. This is source code for Xcode, not an already signed iPhone download.

## Update without losing projects

1. In the old app, open the project list → **… → Export backup**. Save it in Files or iCloud Drive.
2. In your existing Xcode project, copy the exact `PB_BUNDLE_ID` in `Config.xcconfig` and note your signing Team. Keep the old folder and backup.
3. Unzip the new package into a separate folder and open **PurlBloom.xcodeproj**.
4. Put your existing bundle identifier into the new `Config.xcconfig`. Select the same Team for **PurlBloom** and **PurlBloomLiveActivity**. Reuse existing identifiers when updating; inventing new ones creates separate apps and consumes more App IDs.
5. Select **PurlBloom** and your iPhone, then **Run ▶**. Install over the existing app. **Do not delete it first.** Wireless Xcode installation is explained later in this guide.
6. Stop Xcode's debugger and open PurlBloom from the iPhone Home Screen. Check your counters and total time.
7. Open the project and choose **Show / restart Lock Screen** once to replace the old activity with the new version. Test Pause, Resume and + while the phone is locked.
8. Export a fresh backup. Version 1 and 2 backups remain importable; new exports include the pattern shelf, yarn stash and activity history.

The app now writes schema 3. Older app versions cannot open this newer store, so retain the pre-update backup if you need to roll back.

## What changed

| Feedback | Implemented behaviour |
|---|---|
| Upload charts from files | Choose a PDF page or an iOS-readable image from Files, Photos or the camera. JPG/JPEG, PNG and HEIC are supported; other ImageIO-readable raster formats are accepted. Animated/multi-frame images use the first frame. |
| Crop the PDF chart | A visible crop rectangle with draggable corners appears before the chart is saved. Fine crop sliders remain in Edit grid & legend. |
| Detect the chart | Detect regular grid lines, group matching symbols or colours, label each group once, then review and save the draft. |
| Pattern collection | Searchable Patterns tab with thumbnails, designer/category/difficulty/notes, sorting, filtering and reuse in projects. |
| Yarn stash | Photos, brand, yarn name, colourway, dye lot, fibre, weight, fractional skeins remaining, grams/metres, storage location, notes and project links. |
| Main counter in the centre | Large working counter beside +/−, with total project time directly underneath. Other counters sit at the bottom; tap one to promote it. |
| Welcome screen and bottom legend | Home says Good morning/afternoon/evening, Jan. Change the name in Home → Settings. Bottom tabs: Home, Projects, Patterns, Stash, Progress. |
| Weekly summary | Monday–Sunday hours, rows and knitting days, comparison with the previous week, six-week time bars, past-week navigation and editable session history. Optional Sunday 7 pm reminder. |
| Lock Screen loading bug | Bounded timer layout, finite count-up interval, time-limited ActivityKit waits, independent restart path and a simple-timer compatibility option. |

“Any file” cannot literally include arbitrary documents or archives. Word/Pages files, SVGs, spreadsheets and ZIPs should first be exported as PDF or a supported raster image. PDF import is limited to 30 MB and 100 unlocked pages; images to 40 MB, normalized to a maximum 3000-pixel edge. This helps keep on-device scanning and backups manageable.

## Your pattern shelf

Open **Patterns → +** to import from Files. You can also choose or take a photo at the bottom of the shelf. Tap an entry to edit its title, designer, category, difficulty and notes. Open original shows the full PDF or image. Use the filter menu to select a category or sort by title.

Choose **Start a new project** or **Use in an existing project**. PDFs get an editable text guide when first used; each project keeps its own checklist. Images become new charts in the selected project's Chart studio. Replacing an existing PDF guide requires confirmation.

PDFs imported through a project's Pattern & guide page are also retained on the shelf. File and photo imports through the new chart importer are saved there too, so you can return to the original source after cropping. Removing a shelf entry does not remove a source still used by a project.

Existing attached PDFs and chart images are added during the first upgrade. **Patterns already replaced and deleted by older app versions cannot be recovered automatically**; re-import those originals or recover them from an older backup. This app does not access another knitting app's pattern collection.

## Import, crop and scan a chart

1. Open a project → **Chart studio → Add chart**. Enter a name and approximate rows/columns; the scanner can revise these.
2. Open the chart → **Import & crop chart**.
3. Choose **Choose PDF or image from Files**, or use Photos/camera. For a PDF, choose the page containing the chart. You can also choose **Use a page from my pattern PDF** under Chart image.
4. Drag the pink corners around only the stitch cells, excluding row numbers, margins, titles and the legend. Tap **Use cropped chart**.
5. Tap **Scan chart symbols / colours**. Tap **Detect grid lines**, then check the proposed row and column counts. If detection fails, crop more closely and enter them yourself.
6. Select **Lace / symbols** or **Colourwork**, then **Scan cells**. All processing takes place on the iPhone.
7. Tap each detected group. Compare its sample with the original legend and enter its mark, right-side instruction and wrong-side instruction. Set **No stitch** where appropriate. Labelling one group fills all matching cells automatically.
8. Inspect the overlay and groups carefully. A lower matching tolerance splits similar symbols more strictly; higher values can merge different ones. Rescan before labelling if the groups are unsuitable.
9. Confirm that you checked the draft and tap **Save draft**. This replaces the previous grid/legend and resets its position to row 1. Cancel preserves the previous grid.
10. Use **Edit grid & legend** to fix unmatched or incorrectly grouped cells and set reading direction/repeats. Check whether your chart includes wrong-side rows. **Next symbol** stops where an instruction is missing; **Next row** remains available for manual highlighting.

Replacing an image preserves the existing grid, but blocks symbol instructions until you review/save the editor or a new scan. This prevents blindly following a legend mapped to an earlier picture. Row highlighting remains available.

Try `SamplePatterns/ScanPractice.png` first: it is a 20-row × 12-column rectangular practice chart containing five visual groups. The scanner was checked against the actual included image and synthetic fixtures. It is a practice graphic, not a knitting pattern.

### What the scanner can and cannot understand

The app now has image detection. It detects regular grid lines and compares cell appearances; it does not use a trained knitting model or a cloud AI service. This saves entering every repeated stitch individually. It cannot know, just from a shape, whether an empty box means knit, purl or no stitch, or what the designer intends on the wrong side.

Best inputs are straight, sharp screenshots or PDF exports containing one regular rectangular grid. It supports up to 100 rows × 100 columns and groups up to 64 visual types. Perspective distortion, tiny cells, low contrast, uneven spacing, handwritten marks, complex multi-cell cables and charts omitting alternate rows require extra manual work. It does not infer shaping, skipped rows, cable spans or the meaning of repeat borders. Recognition is a draft, not a guarantee.

Other implementations may use template matching, OCR, computer vision or trained models. More automatic semantic interpretation would require representative charts and legends, a labelled evaluation set and careful review rules. The next useful input for tuning this implementation is an original PDF/image of a chart that gives poor results, together with its legend. The small chart thumbnail inside the reference screenshot is not enough to validate a full real pattern.

## Counters and the shared project timer

The central counter is the selected working counter and the one initially shown on the Lock Screen. The other counters appear at the bottom. Tap one to bring it into the centre. Reorder, rename, add or remove counters as before.

**Time belongs to the whole project.** Thirty minutes on the neckline plus forty-five minutes on a sleeve is 1 hour 15 minutes, regardless of which counter you select. Switching counters never resets or splits that timer. Starting a different project's timer pauses the previous project; the Progress tab sums recorded time across projects.

## Your yarn stash

Open **Stash → +**. Enter the yarn details and add a photo if you like. “Skeins remaining” accepts fractions, such as 1.5. Remaining grams/metres are calculated using the amount per skein. Search includes yarn name, brand, colourway, fibre and storage location; the in-stock switch hides zero-quantity entries.

Linking a project is a reference, not automatic consumption tracking. Update the quantity as you use yarn. Barcode lookup, Ravelry integration, a tools inventory and social/community features from the reference app are not included in this update.

## Weekly progress and Sunday reminders

Open **Progress** at any time. Weeks run Monday–Sunday in the phone's local time zone, including daylight-saving changes. On Sunday, Home labels the card **Your Sunday summary**. The current partial week is explicitly compared with the entire previous week; use Previous to compare completed weeks.

Time comes from dated timer sessions, including an active session up to now. A session crossing midnight or a week boundary is apportioned correctly. Counts come from counters with **Include in weekly rows** enabled. The first counter is enabled initially; repeat/stitch counters are off to avoid counting the same work twice. Enable the setting on other genuine row counters, such as sleeves. Manual count edits are not logged as knitting. Decrementing an enabled counter subtracts one from that week's row activity, with displayed totals floored at zero.

Chart row advances can optionally contribute under **Edit grid & legend → Include chart rows in weekly totals**. Leave this off if you also record those rows on a counter. Jumping to a cell does not add rows. Going back and working a chart row again is another advance.

**Detailed time and row history starts with this update.** Older lifetime totals remain intact, but cannot honestly be assigned to previous weeks. Knitting-day/streak records already present are retained. An unattended timer counts elapsed time but does not fabricate new knitting-day streak entries.

For a forgotten timer, pause it and use **Progress → Edit recorded sessions** to correct or delete that session. The project's lifetime total can separately be corrected in **Project details & timer**. Correct both if both totals need changing.

To enable a Sunday reminder: **Home → gear → Sunday summary reminder → Save**, then allow notifications. It fires at 7 pm local time. The notification invites you to open Progress; it does not claim to calculate a finished weekly report while iOS has suspended the app. Statistics are computed when viewed. You can read them without allowing notifications.

## Check the Lock Screen repair

The symptom alone does not prove one exact cause. The revised source addresses the running timer's unconstrained layout and waits that could keep a Live Activity intent busy indefinitely. The running display has fixed bounds; activity updates have a two-second wait limit; restarting no longer waits for an old refresh worker.

1. Install the update over the old app and stop the Xcode debugger.
2. Open PurlBloom from the Home Screen. Start/resume the project timer.
3. Tap **Show / restart Lock Screen**, lock the phone and wake the screen.
4. Test +, −, Next, Pause and Resume several times, including after the app has been in the background.
5. If the running card still fails on your iOS version, open **Home → Settings → Simple Lock Screen timer**, save, then return to the project and restart its controls. The timer continues counting normally; this compatibility display updates its number when you interact or reopen the app.
6. If it still fails, share the iPhone model, iOS version and whether Simple mode works. Device logs from Xcode would help distinguish intent execution from widget rendering failures.

This environment cannot run an iOS device or reproduce your system spinner. The code change is implemented, but resolution of this specific bug remains subject to the above real-device check. Do not delete the app to troubleshoot it.

## Stop reinstalling every seven days

The seven-day expiry comes from Apple's free Personal Team signing, not the app's timer or code. As checked on 25 September 2026, Apple still documents that limit.

| Route | Renewal / expiry | How updates arrive |
|---|---|---|
| Free Xcode Personal Team | Provisioning expires after 7 days | Build/run from the Mac; this can be wireless after pairing |
| Paid membership + TestFlight | Each beta build lasts up to 90 days | Install/update directly in TestFlight; automatic beta updates can be enabled |
| Approved App Store release | No weekly development-profile renewal | Normal App Store installations and updates |
| Approved unlisted App Store release | Same App Store installation route | A direct App Store link; absent from search/listings, with normal updates |

My recommendation is **TestFlight while you are actively testing changes**, then an **App Store release** if you want a normal long-term installation. Unlisted distribution is worth considering for a limited audience, but Apple must approve it; a beta is not eligible, and anyone with the link can obtain an unlisted app. It is not private access control.

The Apple Developer Program is listed at **USD 99 per membership year, or local currency where available**; confirm the Australian price during enrollment. Paying for membership alone does not turn an Xcode-installed development build into an App Store installation. No installation can guarantee compatibility with all future iOS releases.

### Easiest free update without a cable

1. Pair the phone with Xcode once, using a cable and **Trust This Computer** if needed.
2. Open **Window → Devices and Simulators** (or the device-management window in your Xcode version), select the phone and enable **Connect via network** if that option is shown. Newer Xcode versions may manage paired network connections automatically.
3. Keep the Mac and iPhone on the same local Wi-Fi network. Disconnect the cable and confirm the phone remains an available run destination.
4. Open the updated source project with the same bundle identifier and Team. Choose that phone and click **Run ▶**.
5. Stop the debugger and reopen the app normally. Free signing still needs renewal after seven days; Wi-Fi only removes the cable requirement.

### Easiest ongoing update for your girlfriend: TestFlight

1. Enrol the developer in the Apple Developer Program. Your girlfriend only needs the free TestFlight app.
2. Export her app data before changing Teams or bundle identifiers. Those changes can create a different installation; the backup is the transfer route.
3. Build the app in Xcode and finish the device checks in `TESTING.md`.
4. Select the paid Team for both targets. Create the matching iOS app record in App Store Connect.
5. Choose the generic iOS device destination → **Product → Archive**. In Organizer, choose **Distribute App → App Store Connect → Upload**.
6. In App Store Connect → your app → TestFlight, complete the beta information, create an external-testing group, add the build and submit it for beta review when required. Add her as a tester once the build is available.
7. She installs TestFlight, accepts the invitation, installs PurlBloom and enables **Automatic Updates** on its TestFlight page.
8. For future changes, build/upload with a higher build number. She taps Update or receives the automatic update. Her phone does not need to be connected to your Mac or on the same Wi-Fi.
9. Upload a replacement before the current build reaches 90 days, even if you only need to renew a beta. Keep backups before updates.

Sending the source ZIP by AirDrop or email does not install an iPhone app. A signed build still has to be installed through an appropriate Apple distribution route. Xcode Cloud can automate builds later, but is extra setup rather than the simplest first step.

Apple sources checked for these instructions:

- [Free Personal Team limits](https://developer.apple.com/help/account/basics/about-your-developer-account/)
- [Membership enrollment and fee](https://developer.apple.com/programs/enroll/)
- [TestFlight overview](https://developer.apple.com/help/app-store-connect/test-a-beta-version/testflight-overview/)
- [TestFlight expiry and automatic updates](https://testflight.apple.com/)
- [Pair a wireless device with Xcode](https://help.apple.com/xcode/mac/current/en.lproj/devbc48d1bad.html)
- [Unlisted App Store distribution](https://developer.apple.com/support/unlisted-app-distribution/)

## Verification

See `TESTING.md` and `Tests/Core-Test-Results.txt` for actual test results. Core code and chart-analysis logic have been compiled and exercised. Swift source syntax and Xcode references are checked separately. **No full Apple-SDK build, iPhone UI rendering, camera/notification permission test, or physical Lock Screen verification was possible here.** The included source still needs the first Xcode/device build.
