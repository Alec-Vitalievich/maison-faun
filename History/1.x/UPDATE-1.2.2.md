# PurlBloom 1.2.2 — Lock Screen last tap

The Lock Screen Live Activity now displays the selected counter's last + or − tap and how long ago it happened. The expanded Dynamic Island also includes this line on supported phones. Each counter keeps its own last tap when you press Next. Timer pause/resume does not reset it.

The display uses Apple's automatically updating relative date text, so it can advance while the app is suspended. iOS controls the wording and refresh cadence; it may show seconds, minutes or hours. New counters show “No counter taps recorded yet”. Optional activity fields allow older activity payloads to decode.

## Update

1. Export an app backup if possible. Keep PurlBloom installed.
2. Extract the ZIP and open PurlBloom.xcodeproj. Copy your existing PB_BUNDLE_ID into Config.xcconfig and use your existing signing Team for both targets.
3. Connect and unlock the phone, select it in Xcode and click Run.
4. Stop the debugger, open the project in PurlBloom and tap **Show / restart Lock Screen** to replace the older card.
5. Tap + on the Lock Screen. Check the new last-tap line, wait a minute, then try − and Next. Check that pausing/resuming the timer leaves the last-tap date unchanged, and that pressing + in the app updates the card too.

Validation: reviewed shared optional state fields, controller mapping and both display locations; checked ZIP integrity. Swift/Xcode are unavailable in this environment, so this release requires a native build and on-device verification.

Apple reference: https://developer.apple.com/documentation/widgetkit/displaying-dynamic-dates
