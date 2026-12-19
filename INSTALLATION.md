# Installing Atelier de Maison Faun on iPhone

This package contains source for a native iPhone app. Use a Mac with Xcode and an iPhone running iOS 17 or later. The illustrated version of this guide is in **START-HERE.html**.

## Update your existing app

1. Pause your timer. In your current PurlBloom, choose **Projects → ••• → Export backup**. Save it in Files outside the app and check it exists. Keep your current app installed and keep your original configured project folder.
2. Find the bundle identifier of your installed build in your old Xcode project under **PurlBloom → Signing & Capabilities**. Record the team and the **PurlBloomLiveActivity** identifier too. If you previously used Config.xcconfig, check its PB_BUNDLE_ID value. The archive ships with a placeholder.
3. Unzip the new package into a separate folder. Set **PB_BUNDLE_ID** in the new Config.xcconfig to the exact previous main app identifier. The extension uses that same value with .LiveActivity appended. Verify both identifiers in Xcode, including any earlier customisations.
4. Open **PurlBloom.xcodeproj**. Select your original signing team for both PurlBloom and PurlBloomLiveActivity. Choose the **PurlBloom** scheme and your connected iPhone. Press **⌘R** to build and run the update over the installed app.
5. Verify your projects, photos, counters, pattern files and timer totals before changing any guides. Try **Home → Scan pattern → Try the Blossom Sampler** to practise without touching your other projects.

If a previous development build has expired, try running your original configured project with its existing team and identifiers to regain access and export the backup. If a separate empty PurlBloom appears after installing, first check the team and bundle identifiers. Keep the original installation intact.

**Restore backup replaces the data in the open installation.** Use it only if you intend to replace that data. Export anything you want to keep first. Restoring a backup is unnecessary when your projects are already visible.

## First installation

Set a unique PB_BUNDLE_ID in Config.xcconfig. In Xcode, sign in to your Apple account and choose your team with automatic signing for both targets. Connect and unlock your iPhone. Follow the phone and Xcode prompts for trust and Developer Mode if required. Build the PurlBloom scheme with ⌘R. Camera and Photos permissions are used for features you choose.

For a simulator trial, select an iPhone simulator instead of your phone. Test camera capture, sharing and Lock Screen behaviour on the device. For further checks, see [TESTING.md](TESTING.md).
