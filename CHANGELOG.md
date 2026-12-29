# Changelog

## 1.0.0 (unreleased)

### A new name
- Henge is now **iOSMac**: a new icon, new colours, and the new name throughout the app and its code. Everything
  comes from [Henge](https://github.com/Leviidev/Henge) by Leviidev: see [CREDITS.md](CREDITS.md).
- iOSMac installs beside Henge instead of over it. A Mac exported from Henge comes in as it is, and its helper for
  the clipboard and shared folder keeps working.
- `tools/rebrand.py` translates a Henge patch to iOSMac's names, so fixes made there can still be brought here.

### Macs
- **Snapshots**: a Mac as it was, to go back to. They share the disk's blocks (APFS clones), so taking one is
  instant. Going back survives iOSMac being closed in the middle.
- **Duplicate** a Mac, the same way.
- **Ports** of the device that lead to the Mac's: SSH, Screen Sharing, a web server.
- Processors are each Mac's own setting, and a new Mac's disk can be 64 to 512 GB.
- Starting a Mac from Shortcuts, Siri, the Action button or a link (`iosmac://start?name=…`).
- An export keeps the Mac's settings. Henge can still read it.

### While a Mac runs
- A **shortcuts menu**: Spotlight, Mission Control, spaces, Full Screen, Force Quit, Lock Screen and more.
- An **fn** key above the keyboard, for F1 to F12, forward delete, Home, End and the page keys.
- **Game controllers**, as the pointer or as W A S D and mouse look.
- A **performance readout** over the Mac: frames, translated blocks, free memory, temperature.
- A full-size picture of the Mac's screen, saved into Files.
- Shutting down can ask macOS to do it, instead of only pulling the plug.
- A warning before the device's storage runs out under a running Mac.

### Installing
- Use a **restore image from Files** instead of a download.
- **Stop a download**, keeping what has come or deleting it, and see its speed and the time left.
- A long download no longer gives up after 20 interruptions, only after 20 in a row that brought nothing.

### Settings
- **Performance profiles**: Battery, Balanced, Fastest apps, Smoothest.
- A **log viewer** with search, a **report** with serial numbers, addresses and names taken out, and an About page.

### Engine
- **Disk space comes back**: space freed inside macOS can be returned to the device (Details, Give Space Back), which
  until now only ever lost it.
- The shared folder's server answers about 1.6 times as many small requests a second.
- Exported disks leave out empty space in 64 KB pieces instead of whole records.
- The session's screen is no longer redrawn every second for its numbers, a download no longer redraws the app for
  every piece that comes in, and a full log no longer moves itself for each line.
- `make test-portable` and `make test-core`: tests that need no Mac, run on every push.

### Fixed in what came from Henge
- Shared folder: copying or deleting its top level could erase the folder on the device; moving a file onto its own
  folder deleted the file; copying a file onto itself emptied it. A copy that runs out of space no longer leaves half a file.
- Shared folder: a malformed `Range` made the server send a negative length.
- The clipboard could take 25 seconds to arrive after macOS started or an Instant Resume.
- **Mac Hardware Identity did nothing**: what was chosen was cleared again before the Mac started. It works now, and what is
  left empty stays the engine's own, the same at every start. The empty fields no longer show made-up numbers.
- A list of Macs that could not be read was replaced by an empty one, and the next launch deleted every Mac as a leftover.
  They are now listed again from their own folders.
- An import that ran out of space deleted parts of the exported Mac it was reading.
- Exporting again deleted the last export before checking that there was room for the new one.

---

# Henge's changelog

What was in Henge when iOSMac was forked from it, as Henge wrote it.

Henge collects the fixes from the community forks of [Leviidev/Henge](https://github.com/Leviidev/Henge)
into one build, with a few additions, aimed above all at iPad (tested hardware: iPad Pro M4).
Every change keeps its original author in the git history.

### Unreleased

#### The screen is a Magic Trackpad 2
- The session's trackpad is no longer a relative mouse: the engine presents it to the Mac as
  a Magic Trackpad 2 (Apple's vendor multitouch format) on the xHCI USB bus, so the guest's
  own multitouch engine does the pointing and gestures: two-finger scroll, three-finger
  swipes for Spaces, Mission Control and App Exposé, two-finger taps for right-click, and so
  on. Settings > Trackpad picks the input mode: the touchscreen itself, or the volume buttons.
- **Touchscreen mode**: a quick tap is a left click, a quick two-finger tap is a right click,
  and touching then holding presses the button down so moving drags.
- **Volume-button mode** (iPhone): up is left click, down is right click (or swap them), and
  the surface only points and gestures. Settings offers three ways to read the buttons:
  *delay hold* (wait to detect a hold, so the click lags), *tap then drag* (click at once,
  then press down if still held), and *camera intercept* (true press/release via the camera;
  it always runs a frame stream, which the capture interaction needs, so the camera stays on).
- The session controls are now shown with a four-finger tap, leaving three fingers free for
  the Mac's own gestures.
- `devices/xhci.c` generalises the xHCI host to two USB devices (the keyboard and the
  trackpad). The report format follows the Linux kernel's `hid-magicmouse` MT2 support and
  VoodooInput's Magic Trackpad II emulation.

### 0.2.0 (100)

Based on upstream `main` at b744a78.

### Display colour
- macOS no longer looks pale: the half-float display surface is shown as WindowServer wrote it
  instead of being sRGB-encoded a second time. Colour probe for diagnosis (`HV_COLOR_PROBE`).
  — [hungbenjamin402](https://github.com/hungbenjamin402/Henge)
- Colour matching for the iPad's P3 panel (the Mac's frames are tagged sRGB), with live
  *Color matching*, *Linear color conversion* and *Brightness* controls in the session's Details.
  — [sonnx0868](https://github.com/sonnx0868/Henge)

### iPad, Magic Keyboard and trackpad
- Magic Keyboard scrolling calibrated, smoother input, and the device's thermal state in Details.
- Smaller, sharper pointer on iPad, with a size and a sharp-edges setting.
- Video planes copied through the IOSurface's real layout.
  — all three: [sonnx0868](https://github.com/sonnx0868/Henge)
- iPadOS's own hide-keyboard key ends typing, so the Mac takes the full screen again.
  — [gavinnolan](https://github.com/gavinnolan/Henge)
- Screen modes for a Mac on iPad: *Retina* (every pixel of the panel, at 2x), *Performance*
  (about 30% fewer pixels), *Fit this iPad* and *16:9*. Retina is opt-in: it costs a lot of
  emulated GPU work.
  — Retina from [AdamLovattDevOps](https://github.com/AdamLovattDevOps/Henge), Performance from sonnx0868
- 120 Hz ProMotion support, 4 GB default memory on 8 GB iPads, sampling profiler and GPU
  trace/shader dump tools. — [AdamLovattDevOps](https://github.com/AdamLovattDevOps/Henge)

### External display
- A Mac on an external display before iOS 27 too (iOS 17–26), the picture coming back to the
  device when the monitor is unplugged, and unplugging one display no longer freezes the others.
  — [hungbenjamin402](https://github.com/hungbenjamin402/Henge)

### JIT
- At launch, LocalDevVPN is connected first when it is off.
  — [braedonsaunders](https://github.com/braedonsaunders/Henge) (upstream PR #3)
- JIT on cellular: explains the failure and retries instead of blaming LocalDevVPN.
- Personal (free) teams can sign the app: `HENGE_ENTITLEMENTS`.
  — both: [hungbenjamin402](https://github.com/hungbenjamin402/Henge)

### Additions
- **About This Mac can report the device Henge runs on**: a per-Mac *About This Mac*
  setting makes the Mac say it is this iPhone/iPad, with its chip (the config region's
  SoC name) and its name (a boot-time fixup of the firmware's Apple ADT device tree,
  `host/dt_fixup.c`; nothing on disk is patched). A second toggle also reports a model
  identifier so the guest shows a matching icon: the real one when the guest macOS
  knows it, else the newest equivalent it recognises — an iPhone 18 Pro Max on Sequoia
  reports iPhone17,2 (the 16 Pro Max) while the name stays "iPhone 18 Pro Max"
  (`DeviceIdentity.swift`, `make test-identity`).
  CLI: `--soc-name`, `--product-name`, `--model-id`, `--serial`, `--model`.
- **Performance settings** (Settings → Performance), applied each time a Mac starts:
  - *Mac refresh rate*: 60 Hz by default. Every frame is emulated and replayed, so 120 Hz
    halves the CPU left to apps; 120 Hz stays available.
  - *Faster disk writes* (on): `F_BARRIERFSYNC` instead of a full `fsync`.
  - *Quicker wake from idle* (off): an idle CPU watches for work for 50 µs before sleeping.
  - *Superblocks (experimental)* (off): translated code runs on past conditional branches.
  - `Documents/henge-env.txt` still overrides everything.
- **Hide the session controls**: a button left of Keyboard hides the bar over the Mac; a
  four-finger tap brings it back (a hint says so the first three times). iPadOS's own
  three-finger undo/copy/paste bar is turned off inside the session so it doesn't interfere.
- Merges kept the Xcode 27 build: the built-in StikJIT helper and the Liquid Glass icon stay
  (the m4 fork's Xcode 16 changes, which remove them, are left out).
- Display name back to *Henge*; version 0.2.0 (100) so sideloading stores treat it as an update.

### Not included
- `HV_GROUPS` (grouped memory accesses): upstream measured it no faster and it fills the JIT
  region sooner.

### Building

As upstream (see README): Xcode 27, `xcodegen`, `meson`, `rustup` with `aarch64-apple-ios`,
and a built [Husk](https://github.com/Leviidev/Husk) at `~/Documents/Coding/Husk`. Only Husk's
`build_ios.sh libffi glib libslirp` and `build_rppairing_ios.sh` are needed for Henge.
