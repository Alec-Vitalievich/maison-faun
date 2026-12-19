# PurlBloom 1.2 — from download to your iPhone

A beginner's guide to your knitting app. Read the “Before you begin” section first, then follow the numbered steps in order. You do not need to create an Xcode project or copy any Swift code.

Already have PurlBloom installed? Start with `UPDATE-1.2.md`. Export a backup, preserve your exact bundle identifier and signing Team, and install over the existing app. Do not delete it first.

## Before you begin

**This is an app source-code project.** It has to be built and signed with Apple's tools before an iPhone can open it. Downloading the ZIP onto an iPhone does not install the app.

The package contains the app, Lock Screen extension, and tests. All 47 core tests pass, and its Swift syntax and project structure have been checked, but it has **not yet been compiled in Xcode or tested on an iPhone**. The first Mac build may reveal issues that need fixing. If that happens, keep the project and send the first red Xcode error back to this chat.

| You need | How to check |
|---|---|
| A Mac compatible with a suitable Xcode version | Apple menu at top left → About This Mac. Compare your macOS version with [Apple's Xcode requirements](https://developer.apple.com/support/xcode/). |
| Xcode, Apple's free app-building program | Download from the Mac App Store. The version must support the iOS version on the phone. |
| An iPhone running iOS 17 or later | iPhone Settings → General → About → iOS Version. |
| An Apple Account | Used inside Xcode to sign the app. A paid membership is not needed to begin personal device testing. |
| A cable connecting the iPhone to the Mac | USB-C or Lightning, depending on the phone and Mac. |
| Internet for setup and signing | After installation, counters, timing, PDF extraction and OCR work locally. |

An older Mac may not support the Xcode required by a newer iPhone. Installing an old Xcode does not solve that mismatch. Windows alone cannot run this local Xcode installation workflow. In that case, access to a compatible Mac is the next step.

### Choose how to install

**Start with the free personal-testing route below.** Apple's free Personal Team provisioning expires seven days after issuance, so you need to reconnect and run the app again periodically. Free accounts also have limits on devices, apps and identifiers. This project includes both an app identifier and an extension identifier. [Apple's current limits](https://developer.apple.com/help/account/basics/about-your-developer-account/)

For her personal test on her iPhone, your girlfriend can sign into Xcode herself using her Apple Account. This is separate from the Mac's main iCloud account. To distribute builds to her from your developer account, TestFlight is the usual supported route; it requires paid Apple Developer Program membership and setup. That route is explained later.

## Install with Xcode

### 1. Download and unzip the project on the Mac

Download `PurlBloom-iPhone-App.zip` from the chat. Open Finder → Downloads. Double-click the ZIP to unzip it. Open the resulting `PurlBloom` folder.

Keep the whole folder together. You should see `PurlBloom.xcodeproj`, `Config.xcconfig`, `START-HERE.html`, and folders such as `App`, `Core` and `LiveActivity`.

### 2. Install and open Xcode

On the Mac, open App Store, search for **Xcode**, and install the version compatible with your Mac and phone. The download is large. If the App Store says your macOS is too old, check Apple's compatibility table before going further.

Open Xcode once. Accept its licence and allow it to install requested components. Install the iOS platform support when prompted. You can close its welcome window afterward.

### 3. Open the supplied project

In Finder, double-click **PurlBloom.xcodeproj**. If asked which application should open it, choose Xcode.

You do **not** need to choose “Create a new project.” The app and its Lock Screen extension are already configured. If the file sidebar is missing, choose View → Navigators → Project, or press Command-1.

### 4. Give the app a unique identifier

In Xcode's left sidebar, click **Config.xcconfig**. Find this line:

```text
PB_BUNDLE_ID = com.yourname.purlbloom
```

Change it to a unique name, for example:

```text
PB_BUNDLE_ID = com.jamie.purlbloom2026
```

Replace `jamie` with your own distinctive name. Use letters, numbers and dots; no spaces. Press Command-S to save. This setting automatically gives the extension a matching identifier ending in `.LiveActivity`.

Keep the identifier the same when updating an installed copy. Changing it makes iOS treat the build as a different app with separate saved data.

### 5. Add the Apple Account to Xcode

In the Mac menu bar, choose Xcode → Settings. Open **Accounts** or **Apple Accounts**; the label varies by version. Click **+** / **Add Apple Account**, then sign in using Apple's sign-in window.

For free personal testing, the account will normally appear as **Personal Team**. Close Settings when the account is added.

### 6. Select the signing team for the main app

Click the blue **PurlBloom** project icon at the very top of Xcode's left sidebar. In the main editor, find the **TARGETS** list and select **PurlBloom**. Make sure you are selecting a target, not just the project under “PROJECT.”

Click **Signing & Capabilities**. Tick **Automatically manage signing**. In **Team**, select the Apple Account / Personal Team you just added.

Leave the bundle identifier connected to your setting from step 4. Xcode might ask to register the device once it is connected.

### 7. Select the same team for the Lock Screen extension

In the same TARGETS list, select **PurlBloomLiveActivity**. Open **Signing & Capabilities**, turn on **Automatically manage signing**, and select the **same Team**.

Its bundle identifier should be your main identifier plus `.LiveActivity`. For the example above: `com.jamie.purlbloom2026.LiveActivity`.

You do not need to create an App Group, add push notifications, or paste an API key. The `PurlBloomTests` target is for simulator tests; it is not the app you run on the phone.

### 8. Connect and trust the iPhone

Connect the iPhone to the Mac with its cable. Unlock the phone. If it asks **Trust This Computer?**, tap **Trust** and enter the phone's passcode. Accept any Mac prompt to allow the accessory.

If Xcode does not show the phone, open Window → Devices and Simulators. Find the device and follow any pairing or “Preparing device” prompts. Keep the phone unlocked during setup.

### 9. Enable Developer Mode on the iPhone

On the iPhone, open **Settings → Privacy & Security → Developer Mode**. Turn it on. Restart when requested, unlock the phone, and confirm that you want to enable Developer Mode.

If Developer Mode is missing, first connect and pair the phone with Xcode, or try selecting it as the run destination. Then check Settings again. [Apple's instructions](https://developer.apple.com/documentation/xcode/enabling-developer-mode-on-a-device)

### 10. Select the correct app and phone in Xcode

At the top of Xcode, near the triangular **Run ▶** button, find the app/scheme and destination selectors.

Select **PurlBloom** as the scheme and **your iPhone's name** as the destination. Do not choose `PurlBloomLiveActivity`, `Any iOS Device`, or a simulated iPhone for this installation.

### 11. Build and install

Click **Run ▶**, or press Command-R. Xcode will compile, sign, install and open the app. The first build can take longer than later builds.

If the Mac asks to let Apple's signing tool use a certificate in Keychain, follow the macOS prompt. It may ask for the Mac login password.

If the iPhone says the developer is untrusted, open **Settings → General → VPN & Device Management**, select the relevant developer entry if present, and follow its trust prompts. Then run/open PurlBloom again.

If Xcode shows **Build Failed**, click the red issue indicator or press Command-5. Capture the **first red error**, not only the “Build Failed” message. Include your Xcode version and iPhone iOS version when asking for help. Do not delete the app to troubleshoot an existing project without a backup.

### 12. Open it independently of the Mac

Once PurlBloom launches successfully, click Xcode's square **Stop ■** button. On the iPhone, return to the Home Screen and tap the **PurlBloom** icon to open it again. You can disconnect the cable.

This lets you test the app independently of the Xcode debugger. Keep the project folder on your Mac: you need it for updates and weekly free-signing renewal.

## First knitting session

### 13. Create a project and choose your counters

Tap **Create a project** or **+**. Enter a name such as “Pink cardigan.” Choose a project icon and how many counters to start with, then tap **Create**. Open the project. Use **Cover & icon** to add a photo from your camera or Photos.

Use **+** and **−** on each counter. Tap the counter's **…** menu to rename it, set its current number, add a goal or delete it. Tap **Add** for more counters. The project **…** menu contains **Reorder counters**.

Counters are independent. Completing a guide step does not change a counter automatically. You can track total rows, pattern repeats and sleeve rows separately.

### 14. Use the timer

Tap **Start / resume timer**. Tap **Pause timer** when you take a break. Each project's total is saved. Starting a different project's timer pauses the previous one.

If you forget to pause, open the project **… → Project details & timer**. Enter the intended total hours and minutes, choose **Replace saved time…**, and confirm. This also pauses the timer.

### 15. Use the Lock Screen controls

In your project, tap the counter you want to bring into the centre, then tap **Show / restart Lock Screen**. Allow Live Activities if iOS asks. Lock the iPhone with the side button, then wake the screen without opening the app.

The card shows the project, selected counter and timer. Use **+ / −** to count, **Next** to cycle through counters, and **Pause / Resume** to control timing. On supported phones, the compact Dynamic Island shows the count; press and hold it for expanded controls.

“Screen off” means the phone is asleep or locked. It must still be powered on, and you need to wake the screen to press its controls. After a phone restart, unlock it once and reopen PurlBloom to start a fresh Live Activity.

iOS limits a Live Activity to up to eight hours and can dismiss it sooner. Return to the app and tap **Show / restart Lock Screen** again if needed. Removing or hiding the card does not pause the stored timer. If the phone was powered off while a timer was left running, elapsed time away is included and can be corrected in the app. [Apple's Live Activity documentation](https://developer.apple.com/documentation/activitykit/displaying-live-data-with-live-activities)

### 16. Import a PDF pattern

Save the pattern in the iPhone's **Files** app first. From Mail or Safari, the Share button usually offers **Save to Files**; you can also AirDrop a PDF from your Mac.

In PurlBloom, open your project → **Bring your pattern** → **Import pattern PDF**. Choose the PDF from Files. Keep PurlBloom open until scanning finishes.

For an initial test, open `SamplePatterns/PracticePattern.txt` on the Mac using TextEdit, choose File → Print → PDF → Save as PDF, then send that PDF to the phone.

### 17. Review the generated guide

The app extracts selectable text and uses on-device OCR for scanned pages. It organises that text into **draft pattern stages** with source-page references. Headings label stages; reference information is shown separately. Use **Join with next stage** if two stages belong together. Existing guides can use **Rebuild guide as pattern stages**, with one saved copy of the previous steps available to restore.

Read the review notes. Add a size reminder such as “Size S — second number in brackets.” This note does **not** automatically change the pattern. Open each step with **Read / edit**, compare it using **Source PDF**, and adjust the wording for your size if necessary. Add missing steps, and use **Edit** to reorder or remove unwanted introductory paragraphs.

The text-guide scanner does not interpret charts, calculate stitch counts, expand repeats, or resolve simultaneous instructions. Chart studio now provides a separate assisted visual scan, explained in the update walkthrough. All size alternatives and repeat wording are deliberately retained. OCR can mistake `1`, `l`, `k`, stitch abbreviations and symbols. Mark the checklist reviewed only after comparing it with the source. Then check off steps as you knit.

If only a title/header was imported from a mixed PDF, enable **Scan every page with OCR** and re-import it. Replacing a PDF resets its checklist but preserves the project's counters and timer. PDFs must be under 30 MB, have at most 100 pages, and be unlocked. This version's OCR is configured for English.

### 18. Save a backup

Return to the **PurlBloom project list**. Tap **… → Export backup**, then save the JSON file in Files, iCloud Drive or another location of your choice. The backup includes projects, counts, timing, guide edits, PDF patterns, photos, chart grids and images, row reminders, knitting days, reviews, the pattern shelf, yarn stash and weekly activity history.

To restore, choose **… → Restore backup**, select the JSON file and confirm. Restore replaces all current projects and pauses restored timers. Export current work first if you want to keep it.

There is no automatic cross-device sync. Deleting PurlBloom removes its local data. Keep a separate backup, especially before signing changes or updates.

## Try the new features

See `UPDATE-1.2.md` for the complete walkthrough: make a 20-row chart repeat, map stitch symbols, add row reminders, log knitting days, and rate a completed project. The standalone HTML guide includes that walkthrough below.

## When the free installation expires

If the app stops opening about seven days after installation, its free signing profile may have expired. Connect the phone to the same Mac, open the same project, keep the same bundle identifier and Team, select the phone, and press **Run ▶** again.

Install over the existing app. Do not delete it first: deleting removes its saved projects and patterns. Keeping the same signed app identity is intended to retain its data, but a separate backup is still the recovery route if installation requires replacing the app.

## A more convenient sharing route: TestFlight

Once the app builds and passes the device checks, you can distribute beta builds to your girlfriend through TestFlight. This requires Apple Developer Program membership; check the fee and eligibility for your region on [Apple's enrollment page](https://developer.apple.com/programs/enroll/).

1. Enrol in the Apple Developer Program, then select the paid Team for both app targets. Export any existing phone data before changing teams or identifiers.
2. Keep a unique bundle identifier under that Team. In App Store Connect, create a new iOS app record using that identifier. Choose a unique app name if “PurlBloom” is unavailable there.
3. In Xcode, select PurlBloom and the generic iOS device destination. Choose Product → Archive.
4. In Organizer, choose Distribute App → App Store Connect → Upload and follow the validation prompts. If a later build is needed, increment the build number before uploading again.
5. In App Store Connect, open the app's TestFlight tab and wait for build processing. Complete the required beta information and any compliance questions based on the app's actual contents.
6. Create an external-testing group, add the build, and submit it for TestFlight beta review when Apple requires it. Add your girlfriend as an external tester after the build is approved/available.
7. She installs Apple's TestFlight app from the iPhone App Store and accepts the invitation. This installation does not require connecting her phone to your Mac or enabling Developer Mode.
8. TestFlight builds expire after up to 90 days, so upload a replacement build before expiry. TestFlight is a beta distribution route, not permanent App Store publication.

[Apple's external tester instructions](https://developer.apple.com/help/app-store-connect/test-a-beta-version/invite-external-testers/) · [TestFlight expiry information](https://testflight.apple.com/)

## Common problems

| What you see | What to do |
|---|---|
| “Signing requires a development team” | Select a Team under Signing & Capabilities for both PurlBloom and PurlBloomLiveActivity. |
| “Identifier is not available” | Choose a more distinctive `PB_BUNDLE_ID` in Config.xcconfig. If this changes an existing installation's identity, export its data first. |
| The extension identifier must be prefixed by the app's identifier | Keep the extension as the main identifier plus `.LiveActivity`. Remove accidental manual overrides or set both consistently. |
| A Personal Team cannot use a capability | This project does not need App Groups or push notifications. If extra capabilities were added manually, remove those additions and check the original project settings. |
| Phone is missing from Xcode | Unlock it, check the cable, trust the computer, and look under Window → Devices and Simulators. |
| The phone's iOS version is unsupported | Update Xcode to a compatible released version; that may also require updating macOS or using a newer Mac. |
| Developer Mode is missing | Pair the phone with Xcode and select it as the destination, then check Privacy & Security again. |
| The Lock Screen card is missing | Open the app and tap Show on Lock Screen again. Search iPhone Settings for PurlBloom/Live Activities and allow them; also check Allow Access When Locked in passcode settings if your iOS version offers it. |
| The card appears but buttons do not work | Confirm the extension was installed with the app, stop the Xcode debugger, reopen from the Home Screen, and show a new activity. Record phone model/iOS and any error if it still fails. This needs real-device testing. |
| OCR missed or reordered text | Try Scan every page with OCR, inspect the original PDF, and edit the draft. Multi-column or chart-heavy patterns can need substantial manual work. |
| An imported PDF is password protected | Use an unlocked copy you can open normally, then re-import. |
| Timer total is too high | It was left running while you were away. Pause it and correct the saved time in Project details. |
| App stopped opening after a week | Renew the free installation from Xcode using the same Team and bundle identifier. |
| Build Failed | Send the first red error, Xcode version and iOS version back to the chat. The source has not been Apple-SDK compiled in this workspace. |

## A short first-run check

Before putting real knitting progress into the app, create a disposable project. Check that several rapid counter taps save correctly, a pause excludes break time, Lock Screen buttons update the same project, and an exported backup restores the counters and PDF. `TESTING.md` includes the fuller checklist and Xcode test instructions.

The package uses Apple frameworks only: SwiftUI, PDFKit, Vision, PhotosUI, UIKit, AVFoundation, ImageIO, ActivityKit, WidgetKit and App Intents. There are no external AI services or API keys to set up.
