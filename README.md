# Extreme IPTV for iPhone

The iPhone version of Extreme IPTV, a personal player for an Xtream Codes IPTV subscription.
It is written in SwiftUI. The Android / Fire TV app (`extremeiptv` repo) is the reference for how everything behaves.

Nothing is hard-coded: you type your server, username and password into the app, and they are stored
only on your iPhone, in the Keychain.

## How it gets built

You don't need a Mac. Every time code is pushed to this repo, GitHub builds the app on one of its Macs
(see `.github/workflows/build.yml`):

1. Open the repo on GitHub → **Actions** tab → the newest **Build iPhone app** run.
2. A green check means it built. Scroll down to **Artifacts** and download **ExtremeIPTV-ipa**.
3. Unzip it. Inside is `ExtremeIPTV.ipa`, the app file.

The build is *unsigned*. Sideloadly signs it with your Apple ID when it installs it.

## Installing on your iPhone from Windows (Sideloadly)

One-time setup:

1. Install **iTunes** and **iCloud** from Apple's website (the versions from apple.com, *not* the Microsoft Store ones).
   Sideloadly needs their drivers to talk to the iPhone.
2. Install **Sideloadly** from https://sideloadly.io
3. Connect the iPhone with a USB cable, unlock it and tap **Trust** when it asks about this computer.

Each install:

1. Open Sideloadly. Your iPhone should appear at the top.
2. Drag `ExtremeIPTV.ipa` onto the Sideloadly window.
3. Type your Apple ID email and click **Start**. Enter your Apple ID password and the 6-digit code when asked.
4. The first time only, on the iPhone:
   - **Settings → Privacy & Security → Developer Mode → On**, then let it restart and confirm.
   - **Settings → General → VPN & Device Management** → tap your Apple ID → **Trust**.
5. Open Extreme IPTV.

### Free Apple ID vs paid developer account

- **Free Apple ID:** the app stops opening after **7 days**. Run Sideloadly again with the same .ipa to renew it.
  Your logins and settings are kept. (Sideloadly can also do this automatically over Wi-Fi. See its "Auto refresh" option.)
- **Paid Apple Developer Program ($99/year):** the app lasts a year between re-installs.

Installing a newer build works the same way and keeps your data.

## Plain http servers (App Transport Security)

By default iOS only lets apps connect to `https://` addresses. This is called App Transport Security (ATS).
Most IPTV providers use plain `http://` for both their API and their streams, so the app would not be able
to reach them.

The app sets `NSAllowsArbitraryLoads` (in `project.yml`), which turns that block off for every address.
It has to cover every address because the server is something you type in, so it can't be listed ahead of time.

What that means in practice:
- The app can talk to your provider over `http://`, like the Android app does.
- Anything sent over plain http is unencrypted, including your IPTV username and password, which are part of
  every Xtream request and stream address. That's true on Android too. It's how the Xtream system works.
  If your provider offers an `https://` address, use it.
- This setting only affects this app, not the rest of your iPhone.

## Two video engines

- **Apple's player (AVPlayer)** plays `.m3u8` (HLS) and `.mp4` streams. It supports Picture in Picture and AirPlay video.
- **VLC (MobileVLCKit)** plays everything else: `.ts` live streams, `.mkv`, `.avi`, and so on.
  It has no Picture in Picture, and AirPlay carries only the sound (use Screen Mirroring to send video).

The app picks the engine automatically from the stream type. If Apple's player fails on a movie, VLC gets a try.
VLCKit is open source (LGPL), made by the VideoLAN team. It is the only third-party code in the app and is
downloaded by CocoaPods during the build.

## If you ever use a Mac

Install Xcode, XcodeGen and CocoaPods (`brew install xcodegen cocoapods`), then in this folder run
`xcodegen` and `pod install`, and open **ExtremeIPTV.xcworkspace**. In the project's
**Signing & Capabilities**, pick your team (your Apple ID).

## Project layout

- `project.yml`: project settings (bundle id, iOS version, Info.plist values)
- `ExtremeIPTV/App`: app start-up and shared state
- `ExtremeIPTV/Core`: the Xtream API client, Keychain, descriptions and guide (with their cache), error/crash log
- `Widgets` and `Shared`: the Lock Screen / Dynamic Island live score
- `ExtremeIPTV/Sports`: ESPN scores, My Teams, score alerts and matching games to your channels
- `ExtremeIPTV/Playback`: the player, its two engines, resume spots and watched marks
- `ExtremeIPTV/Features`: the screens (login, lists, descriptions, player, settings)
- `ExtremeIPTV/UI`: colors and shared view helpers

## Descriptions and the TV guide

Movie and series descriptions are only downloaded when you open one. They are
kept on the phone (movies 7 days, series 6 hours so new episodes appear), and an
older copy is shown if the server can't be reached. The Live TV guide is kept for
5 minutes. Settings → "Clear saved pictures and descriptions" empties both.

## Sports

Scores come from ESPN's free public scoreboard (site.api.espn.com); no account
is needed. Tapping a game lists your Live TV channels that carry its network
(favorites first). Press and hold a game to pin a team: pinned teams show under
My Teams, and while the app is open you get a banner when they score (not for
the game you're watching). The ESPN Shows tab checks your channel guide to see
which shows are on right now.

## Live scores on the Lock Screen (Live Activities)

A game can show its live score on the Lock Screen and in the Dynamic Island.
Tapping it opens the app and plays the best matching channel.

- Pinned teams' games start one by themselves when they go live (while the app is open).
- Any game: press and hold it in Sports → **Follow on Lock Screen** (or the Follow button in its channel list).
- The final score stays 10 minutes, then goes away.

There's no server sending updates, so the score updates while the app is open or
playing video (also in the background), and now and then when iOS lets the app wake
up in the background (keep **Background App Refresh** on for the app in iPhone
Settings). If the score hasn't updated for a while, the activity shows when it last did.

Team logos are shared with the Lock Screen through an App Group
(`group.com.micah.extremeiptv`). If your signing setup doesn't create it, the
activity shows colored team badges instead. The Live Activity is a small add-on
(a widget extension, `Widgets/`) with its own bundle id `com.micah.extremeiptv.widgets`;
with a free Apple ID it uses one more of your App IDs.
