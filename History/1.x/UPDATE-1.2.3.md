# PurlBloom 1.2.3 — photo picker build fix

Fixes “Main actor-isolated property loading can not be referenced from a Sendable closure” in MediaSupport.swift. The label now captures an immutable String computed on the main actor. Photo loading and its state updates remain on the main actor. This includes the previous counter and Lock Screen last-tap features.

## Easiest fix for an existing configured project

Copy App/MediaSupport.swift from this package over the same file in your existing PurlBloom/App folder. This preserves your local signing settings and bundle identifier. In Xcode choose Product > Clean Build Folder, then select PurlBloom and your unlocked, connected iPhone and click Run. Wait for both build and installation to succeed.

Alternatively use this whole project, copying your existing PB_BUNDLE_ID into Config.xcconfig and selecting your existing signing Team for both PurlBloom and PurlBloomLiveActivity. Do not delete the iPhone app; keep backups of your knitting data.

The “not stripping binary because it is signed” lines are warnings, not this compiler error. Do not disable code signing to suppress them. A failed build cannot install a refreshed copy of the app. If the build and installation succeed but the phone still refuses to open the app, capture the exact iPhone message and any Xcode installation error.

Validation: checked the changed source and ZIP integrity. Swift and the Apple SDK are unavailable here; the native Xcode build and a photo-selection check remain necessary.
