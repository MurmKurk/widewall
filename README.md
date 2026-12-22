# Widewall

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="Assets/readme/desk-dark.webp">
  <img src="Assets/readme/desk-light.webp" alt="The Widewall window: a scale model of a MacBook and two displays on a desk, with one landscape running across all three.">
</picture>

Wallpapers for people with more than one display. One picture can run across all of your displays, lined up the way they actually stand on your desk, sized in millimetres, so a mountain does not change height when it crosses a bezel.

A menu bar app for macOS. No account, no analytics. It goes online for one thing only: wallpapers from wallhaven.cc and 512pixels.net, when you open Discover, or on the first start when you have none of your own yet.

<picture>
  <source media="(prefers-reduced-motion: reduce)" srcset="Assets/readme/sweep-still.webp">
  <img src="Assets/readme/sweep.webp" alt="Three wallpapers take over from each other, each behind a streak of light that runs over the three displays.">
</picture>

## What it does

- **Three ways to place a picture.** Normal (one picture per display), Spread (one picture across all displays) and Per Display (a different picture on each). Drag the picture on a scale model of your desk; zoom with pinch or ⌘-scroll.
- **A sweep of light.** A new wallpaper arrives behind one streak of light that runs over all your displays and slips behind the gap between them. With Reduce Motion on, the wallpaper simply changes.
- **Moving wallpapers.** A video (MOV, MP4 or M4V) works like a picture, also spread across displays. It pauses when nobody can see it and in Low Power Mode. Pick another wallpaper anywhere, in System Settings or in another app, and Widewall steps aside at once.
- **A desk that measures itself.** Every display shows four codes, you take one photo, and Widewall works out the gap and the heights. Or drag the displays on the model while lines run over the real ones: straight lines and a round circle mean it fits.
- **Remembers every desk.** Displays can stand next to each other, above each other or both. Widewall keeps a setup for each combination of displays and switches when you plug in or leave.
- **Sharpness check.** Shows per display whether a picture is sharp, soft or blurry before you set it, and which zoom makes it sharp again.
- **Rotations.** Every 5 minutes up to every day, shuffled or in order, with separate rotations for light and dark mode. A ruler of 24 hours shows what will be on your desk and when.
- **Discover.** Search wallhaven.cc and 512pixels.net, see a picture on your own desk before you download it, and keep only what you like.
- **Screen saver.** Shows the wallpaper of the moment on each display, or a rotation of its own, optionally with a clock.
- **Menu bar.** Next, previous, pause, favorite, never show again, and global shortcuts you record yourself.

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="Assets/readme/rotations-dark.webp">
  <img src="Assets/readme/rotations-light.webp" alt="The Rotations tab: a ruler of 24 hours with the wallpaper of every hour, and below it one rotation for light and one for dark mode.">
</picture>

## Requirements

macOS 26 (Tahoe) or later. The app is built for Apple Silicon and Intel. It was developed and tested on Apple Silicon with macOS 27. On macOS 26 only the automated tests have run, and the Intel build compiles but has not been run.

## Install

### From a release

1. Download `Widewall.zip` from the [Releases page](https://github.com/MurmKurk/widewall/releases/latest) and unzip it.
2. Drag Widewall to Applications and open it.
3. macOS will refuse the first start, because the app is not signed with a paid Apple developer account. Open **System Settings > Privacy & Security**, scroll down, and click **Open Anyway** next to Widewall. You only do this once.

### From source

You need Xcode 26 or later.

```sh
git clone https://github.com/MurmKurk/widewall.git
cd widewall
swift test
./build.sh
```

`./build.sh` builds a universal app and installs it in `~/Applications`. `./build.sh --no-install` leaves it in `build/`.

## Your data

- Pictures: any folder you choose, `~/Pictures/Wallpaper` by default. Widewall reads the folder and never moves or edits your files. When you move them yourself, favorites and positions come along.
- Settings and the library: `~/Library/Application Support/Widewall`.
- Discover downloads go to a `Discovered` folder inside your pictures folder; previews you only looked at are cached and capped at 500 MB.

Coming from a version called Backdrop or Behang? Widewall copies your settings over on first start and leaves the old folder alone.

## Display sizes

Widewall reads the size in millimetres from the display itself, because macOS rounds it to whole centimetres. If a display reports a wrong size, open the setup menu at the top right, click **Edit** next to your desk, select the display and type the size you measured.

## Licenses

Widewall is MIT licensed, see [LICENSE](LICENSE). It links [DockProgress](https://github.com/sindresorhus/DockProgress) and bundles the font [Hanken Grotesk](https://github.com/marcologous/hanken-grotesk), see [THIRD-PARTY-NOTICES.md](THIRD-PARTY-NOTICES.md).
