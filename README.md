<p align="center">
  <img src="docs/banner.png" alt="iOSMac: macOS on your iPhone and iPad">
</p>

<p align="center">
  <a href="#install">Install</a>
  ·
  <a href="#what-iosmac-adds-to-henge">What's new</a>
  ·
  <a href="docs/architecture.md">How it works</a>
  ·
  <a href="CREDITS.md">Credits</a>
  ·
  <a href="https://github.com/KingAR1000/iOSMac/releases">Releases</a>
</p>

<p align="center">
  <a href="https://github.com/KingAR1000/iOSMac/actions/workflows/ci.yml"><img src="https://img.shields.io/github/actions/workflow/status/KingAR1000/iOSMac/ci.yml?branch=main&style=flat-square&labelColor=111111&label=CI" alt="CI"></a>
  <a href="LICENSE"><img src="https://img.shields.io/badge/licence-GPL--2.0--or--later-6848F0?style=flat-square&labelColor=111111" alt="GPL-2.0-or-later"></a>
</p>

> [!NOTE]
> iOSMac is a fork of **[Henge](https://github.com/Leviidev/Henge)** by [Leviidev](https://github.com/Leviidev). The
> emulator, the JIT, the graphics and the on-device installer are Henge's work, and iOSMac would not exist without it.
> Everyone whose work is in here is in [CREDITS.md](CREDITS.md).

Download macOS, install it on the device, and use it.

- **Own emulator** — iOS gives apps no hypervisor, so iOSMac runs the Mac's arm64 code through its own JIT, with its own MMU and devices. It doesn't use QEMU or Virtualization.framework.
- **Installs on the device** — iOSMac downloads Apple's restore image and restores it the way a Mac does. No Mac needed, and nothing is decrypted or patched.
- **Graphics** — macOS draws through a virtual GPU, and iOSMac replays its commands with Metal. Safari and Electron apps like Discord draw on it.
- **Touch** — The screen is a Magic Trackpad 2: two fingers to scroll, and the Mac's own gestures work on it — three-finger swipes for Spaces and Mission Control and more. The volume buttons are its buttons: up clicks, down right-clicks, hold to drag. Esc, Tab, Control, Option and Command sit above the keyboard.
- **Keyboard and mouse** — On iPad, a Magic Keyboard or a Bluetooth keyboard and mouse drive the Mac directly.
- **External display** — During a Mac session, connect a display with a video-capable USB-C cable or a USB-C/HDMI dock. The mode activates automatically: the monitor shows the Mac, while the iPhone or iPad keeps its trackpad and keyboard controls. Disconnect to return the image to the device. The existing guest resolution is preserved. On iOS 17–26 the same happens through an older iOS route, not yet tried on hardware; outside a Mac session the display mirrors the device. USB-C video is user-confirmed on an iPhone 17 Pro running iOS 27 (development build 0.1/2).
- **Sharing** — Copy and paste between macOS and the device, and a shared folder that shows up in Files and on the Mac.
- **Fits the screen** — On iPad, a new Mac gets a screen the shape of the iPad's, so there are no black bars.

Henge's measurements, on an iPhone 17 Pro: macOS reaches the lock screen in about 15 seconds, and Discord opens in about 15 more.

## What iOSMac adds to Henge

- **Snapshots** — Keep a Mac as it is before something risky, and go back in a tap. They take no room until the disk changes. A whole Mac can be duplicated the same way.
- **Ports into the Mac** — SSH into it, or open the web server it runs in Safari on the same device. Closed to your network unless you open them.
- **Disk space comes back** — What you delete inside macOS can be returned to the device.
- **Shortcuts menu and function keys** — Spotlight, Mission Control, Force Quit, Lock Screen and more in two taps, and F1 to F12, Home, End and Page keys above the keyboard.
- **Game controllers** — As the Mac's pointer, or as W A S D and mouse look.
- **Performance** — Profiles from Battery to Smoothest, and a readout of frames, memory and temperature over the Mac.
- **Each Mac its own** — Processors and disk size (up to 512 GB) for each one.
- **Installing** — Use a restore image you already have, stop a download and go on later, and see its speed and the time left.
- **Shortcuts and links** — "Start my Mac in iOSMac", the Action button, or `iosmac://start?name=Work`.
- **When something goes wrong** — A log viewer in the app, and a report without your serial numbers and names.
- **Fixes** — Several ways to lose a shared folder, an imported Mac or the whole list of Macs are gone. The [changelog](CHANGELOG.md) has them all.

These are new and have not been run on a real device yet: see [what is tested](#what-is-tested).

## Install

Sideload `iOSMac.ipa` from [Releases](https://github.com/KingAR1000/iOSMac/releases) with SideStore or AltStore, or install `iOSMac.tipa` with TrollStore or TrollStore Lite. To get updates in SideStore or AltStore, add iOSMac's source, `https://raw.githubusercontent.com/KingAR1000/iOSMac/main/repo.json`. There is no release yet: until the first one, build the IPA on GitHub from the Actions tab (**Build iOSMac IPA**, Run workflow), or on a Mac as [below](#building). iOS or iPadOS 17 or later, on an A14 or M1 chip or newer.

**Coming from Henge?** iOSMac installs beside it. In Henge, export your Mac (its settings, Export), then in iOSMac tap + and **Bring in a Mac from a computer**, and choose the folder.

- **JIT** is required: StikDebug, TrollStore (which stops at iOS 17.0), TrollStore Lite (which needs a jailbreak), a jailbreak on its own, or the StikJIT helper built into iOSMac (iOS 26 or later).
- **Storage:** about 43 GB free for macOS Sequoia. That's 17 GB for the download, which you can delete afterwards, and 26 GB for the Mac.
- **Memory:** a Mac gets 4, 6 or 8 GB. Sign iOSMac with the increased memory limit entitlement if your certificate has it.

Then open the Install tab, pick macOS Sequoia 15.6.1, and keep iOSMac open with the device plugged in. Tahoe 26.6.2 and macOS 27.2 are offered too: both install and run on an iPhone 17 Pro, though Tahoe's first setup is slow and macOS 27 is the slowest (Safari's pages may stay blank on it). Sonoma 14.6.1 and Ventura 13.6 are smaller downloads (14.1 and 12.3 GB) for devices short on storage: they install, set up, and run Safari (both tested on an iPhone 17 Pro). Monterey isn't offered yet: it installs, but its desktop never appears.

## Sharing with the Mac

Do this once for each Mac: open Terminal on the Mac, then in iOSMac open Details and tap **Type the Set Up Command**. Press Return on the Mac, and choose Allow when macOS asks about `iosmac-agent` and local networks. It needs the Mac's keyboard layout to be U.S.

Then an iOSMac folder in the Mac's home folder is the same folder as Files › iOSMac › Shared. What you copy on the Mac is copied on the device too, and the paste button pastes from the device into the Mac.

## Known limits

- Signing in to an Apple Account inside macOS fails with a verification error.
- Graphics are tested on macOS's own apps, Chrome, Firefox, VS Code and Discord. Other apps may draw wrongly.
- On macOS Sonoma, switching to a dynamic wallpaper (such as Sonoma) can stop the screen updating; opening any app brings it back. On Ventura, the Calendar icon in the Dock is missing its date.
- For the first few minutes after you log in, macOS is busy starting up in the background, so apps open more slowly.
- One Mac runs at a time. After installing macOS, quit iOSMac and open it again before starting it.
- iPadOS keeps some keyboard shortcuts for itself, such as Command-Tab.
- It's emulation, so it runs slower than a real Mac.

## What is tested

- **On a real iPhone, by Henge:** installing, starting and using macOS on an iPhone 17 Pro.
- **By iOSMac's automatic checks:** the shared folder's server, the disk, exports, port forwarding, snapshots and the app's logic have tests that run on every push. The app and its renderer are compiled there too.
- **Not yet, by anyone we know of:** iOSMac's own additions on a real device. Expect rough edges, and keep an export of any Mac you care about.

## Building

To use iOSMac, install the [latest release](https://github.com/KingAR1000/iOSMac/releases). Every change lands on `main` as it's made, so `main` can be unfinished between releases.

On a Mac with Xcode 27 or later and `xcodegen`. iOSMac takes StikJIT, on-device pairing, libslirp and glib from a built [Husk](https://github.com/Leviidev/Husk) checkout at `~/Documents/Coding/Husk` (set `HUSK` to use another path):

```bash
ios/scripts/fetch_deps.sh
tools/build_ios_restore.sh
make ios-lib
ios/scripts/package_ipa.sh
```

That produces `~/Desktop/iOSMac.ipa`, and `package_ipa.sh --trollstore` writes `iOSMac.tipa`.

`make` builds the engine for the Mac, `build/iosmacvm`, and `make test` runs its tests. `make test-portable` and `make test-core` need no Mac: they run on Linux too, with gcc, libslirp and Swift.

To make a release, push a tag such as `v1.0.0`: GitHub builds the files and drafts the release. Once it is published, `python3 tools/update-source.py` adds it to the SideStore and AltStore source.

To bring a fix over from Henge, pipe its patch through `tools/rebrand.py`, which translates the names.

## Licence

GPL-2.0-or-later. iOSMac compiles in usbmuxd (GPLv2 or GPLv3) and code from Husk (GPL-2.0-or-later), so the shipped binary is a combined GPL work. It cannot go on the App Store. See [docs/licensing.md](docs/licensing.md).

macOS and the Mac's boot ROM are Apple's and aren't part of iOSMac. iOSMac downloads both from Apple when you install. macOS, Mac, iPhone and iPad are trademarks of Apple Inc., which has nothing to do with iOSMac.
