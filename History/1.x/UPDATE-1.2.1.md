# PurlBloom 1.2.1 — last counter tap

Each counter now shows its most recent + or − button press, for example “Last tapped + · 10 minutes ago”. The main counter and the other counter list refresh this label every minute while visible. Under one minute it reads “just now”.

Each counter remembers its own time across closing the app, switching counters and backup/restore. Lock Screen +/− presses also update the saved time shown inside the app. This release does not add another elapsed-time display to the Lock Screen card. Pausing the knitting timer does not pause time since the last tap. Editing a count manually does not count as a button tap. Existing counters show “No counter taps recorded yet” until their next press.

## Install over your current app

1. Export a backup from PurlBloom if you can open it. Do not delete the existing app.
2. Extract this ZIP and open PurlBloom.xcodeproj.
3. In Config.xcconfig, copy the exact PB_BUNDLE_ID from your previous working project. Select the same signing Team for PurlBloom and PurlBloomLiveActivity.
4. Connect and unlock the iPhone. Select PurlBloom and your actual phone in Xcode, then click Run. Keep the phone unlocked during installation.
5. Stop the Xcode debugger, open PurlBloom normally, and press +. The label should say “Last tapped + · just now”, then “1 minute ago” after a minute. Check a Lock Screen press and return to the app as well.

New portable model tests were added but could not be run because Swift is unavailable in this environment. They cover timestamps, separate counters, saving/restoring, older data and elapsed labels. An Apple SDK build and real-device UI check are still required; this update was prepared in Linux.
