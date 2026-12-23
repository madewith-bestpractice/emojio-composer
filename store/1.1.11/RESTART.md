# Restart notes: Emojio 1.1.11 (written 2026-12-22, before the drive-cable shutdown)

Work in `/Volumes/GetawayCar/GitHub/emojio-composer-note-icon`, branch `singing-note-icon` (pushed).
Working style, relayed from Brendan by the Moving Mask session: "please include in all the restart prompts to use mix of medium and high effort agents as warranted".

## Approved by Brendan
Submit 1.1.11 (23) for iOS and Mac with the new icon, subtitle and iPhone/iPad keywords, and start the icon test on Google Play.

## Done
- Both store packages built and checked: `app/build/out-ios/*.ipa`, `app/build/out-mac/emojio.pkg`.
- App Store Connect: version 1.1.11 created on IOS and MAC_OS, text set and read back. Release type AFTER_APPROVAL.
- Play: experiment "Icon: singing note vs current (Dec 2026)" saved as a DRAFT (experiment 7711442802308778191; Console account is /u/2).

## Next
1. Confirm both uploads arrived (build 23, `asc_status.py` / `ios_release.py wait`). If one is missing, upload that package again with `bp-tools/store-api/upload_ios.sh`.
2. For each of IOS and MAC_OS: `ios_release.py 6789785325 1.1.11 wait --build 23 --platform <P> --send`, then `check`, then `submit --send`.
3. Play: Brendan must answer the AI asset declaration (Claude drew the icon; the AI label was recommended). Then Save, and send for review from Publishing overview. Check nothing else is in review first.
4. Once Apple shows both builds: delete `app/build`.

## Waiting on Brendan
- The Play short description change comes after the icon test. `main` still has the old website icon; merging deploys the site.
- UI ideas offered for 1.2: pin Play, Random and Undo at the bottom on phones; one menu for the rest; keep Premium visible; drop the "Active" box; show 8 beats. Fun ideas: record your own sound, emoji that hop as they play, starter songs, longer songs.
