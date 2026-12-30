![Maison Faun illustrated interface mockup](docs/preview.png)

# Atelier de Maison Faun

**iPhone · iOS 17+ · SwiftUI · v2.10.0**
[Interactive preview](https://alec-vitalievich.github.io/maison-faun/) · [BariStore & updates](https://alec-vitalievich.github.io/maison-faun/#install) · [Download source ZIP](https://github.com/Alec-Vitalievich/maison-faun/archive/refs/heads/main.zip) · [Install](#install) · [User guide](GUIDE.md) · [Release notes](CHANGELOG.md)

Pick up your knitting where you left off. Open a project to see the current instruction or chart just above the counter. Tap **+** after finishing a row, or **−** to undo a tap.

## Knit your size

Tap **Choose size** above the instructions and confirm the order in your pattern. For S, M, L, choosing M turns “Cast on 80 (84, 88) sts” into “Cast on 84 sts”. The guide and linked Lock Screen use the same choice. Switch back to **All sizes** at any time. See the [size guide](GUIDE.md#choose-size) for supported formats.

## Try a pattern

Choose **Home → Scan pattern → Try the Blossom Sampler**. The [practice PDF](SamplePatterns/Blossom-Sampler.pdf) is included. Follow the ribbing, then watch the highlighted row move through the chart.

- **Read a pattern.** Import a PDF, scan paper or use a photo. Check the suggested sections and chart grids against the original before knitting.
- **Count from the Lock Screen.** Link the section counter and tap **Show / restart Lock Screen**. The Live Activity shows written cues when available. Open the app for the full chart.
- **Check your yarn.** Weigh what’s left twice to see whether it should last to the end.
- **Keep a journal.** Add a cover photo, track yarn and row notes, correct a session timer and review progress by week or project.

## Install

**On iPhone** open the [installation page](https://alec-vitalievich.github.io/maison-faun/#install) in Safari. It shows when an IPA is available. Install from the BariStore source to receive new versions under **My Apps → Updates**. Back up before replacing a file installation. Reuse the original App ID and signing team.

**To build from source** you need a Mac with Xcode. The source on this branch and the packaged IPA can have different versions. For a quick trial, open **PurlBloom.xcodeproj**, choose an iPhone simulator and press **⌘R**.

1. Download and unzip the source. Set a unique `PB_BUNDLE_ID` in [Config.xcconfig](Config.xcconfig).
2. Open **PurlBloom.xcodeproj**. Select your signing team for both **PurlBloom** and **PurlBloomLiveActivity**.
3. Choose the **PurlBloom** scheme and your connected iPhone. Press **⌘R** and follow the signing and Developer Mode prompts.

**Prefer an IPA?** Run `bash BUILD-IPA.command` from the project folder on your Mac. Sign the resulting `IPA-Output/MaisonFaun.ipa` with your sideloader. Keep the Live Activity extension for Lock Screen controls.

## Privacy and backups

Projects, patterns and photos are stored locally. Pattern recognition uses Apple frameworks on the device. **Projects → ••• → Automatic backups** saves copies to a folder you choose and keeps the last three. Before updating, choose **Projects → ••• → Export backup**. Keep the installed app, original team and bundle IDs. Backups can contain private patterns and photos.

## Explore the project

Open **START-HERE.html** locally for an illustrated tour. Run `swift test` for core checks. Test device features separately.

[Installation and updates](INSTALLATION.md) · [Development](DEVELOPMENT.md) · [Testing](TESTING.md) · [Report a bug](https://github.com/Alec-Vitalievich/maison-faun/issues/new/choose) · [Usage rights](RIGHTS.md)


## Publishing updates

A push to main that raises the Xcode marketing version triggers the release workflow. Increase the build number too. Use the commit subject for public release notes. The workflow runs core tests, builds the unsigned device IPA, uploads a versioned GitHub Release and verifies the download before updating the BariStore feed. Existing versions are skipped. To retry after a fix, choose Actions → Publish to BariStore → Run workflow on main.
