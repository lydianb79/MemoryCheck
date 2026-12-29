<p align="center">
  <img src="Resources/icon_1024.png" width="160" alt="MemoryCheck icon">
</p>

<h1 align="center">MemoryCheck</h1>

<p align="center">A tiny macOS menu bar app that shows your <b>effective free memory</b> and <b>total CPU load</b>.</p>

<p align="center">
  <img src="Resources/screenshots/menubar.png" width="253" alt="Menu bar item showing free memory and CPU load">
</p>

<p align="center">
  <img src="Resources/screenshots/popover-dark.png" width="260" alt="MemoryCheck popover in dark mode">
  &nbsp;&nbsp;
  <img src="Resources/screenshots/popover-light.png" width="260" alt="MemoryCheck popover in light mode">
</p>

---

## What it shows

The menu bar reads something like **`7.2 GB · CPU 13%`** and updates every 2 seconds. It keeps the same width as the numbers change, so neighbouring menu bar items don't jump around.

Click it for the details:

| Section | Values |
|---|---|
| **Memory** | Effective free memory out of total RAM, with a bar coloured by memory pressure |
| | App memory, wired, compressed, cached files, truly free, swap used |
| | Memory pressure: Normal / Warning / Critical |
| **CPU** | Total CPU load across all cores, split into user and system, with a bar (blue, yellow above 50%, red above 80%) |
| **GPU memory for AI models** | How much memory the GPU may use, with a switch to raise it (see below) |

### GPU memory for local AI models

Local AI models (Ollama, LM Studio, MLX) run on the GPU, and macOS caps how much memory the GPU may use, about 74% of RAM by default. The popover shows the current cap and has a switch to raise it to **RAM minus 3 GB** (13 GB on a 16 GB Mac), which makes room for a bigger model without a restart.

- Switching it on or off asks for your administrator password. It runs `sysctl iogpu.wired_limit_mb=…`.
- Switching it off restores the exact value it had before, normally `0` (the macOS default).
- A restart also resets it to the default.
- Reload the model after switching, so it sees the new limit.
- Leave the other apps light while it's raised. macOS itself only has ~3 GB left.

### How "effective free" is calculated

```
effective free = total RAM − (app memory + wired + compressed)
```

This matches how Activity Monitor calculates "Memory Used". Cached files and purgeable memory count as free, because macOS can reclaim them right away. The "truly free" figure is usually tiny on a Mac and isn't a useful measure on its own.

CPU % is measured from the change in the system's CPU tick counters between samples. 100% means every core is busy.

## Install

1. Download `MemoryCheck-1.1.dmg` from the [latest release](../../releases/latest) and open it.
2. Drag `MemoryCheck` onto the Applications shortcut.
3. Open it from Applications. It's signed and notarized by Apple, so macOS only asks you to confirm the first time.

There's no Dock icon. Quit from the popover, or press ⌘Q while it's open. To start it at login, add it in **System Settings → General → Login Items**.

Requires macOS 13 Ventura or later. The release build is for Apple silicon; on an Intel Mac, build from source.

## Build from source

You need the Xcode command line tools. No Xcode project is required.

```bash
./build.sh
open MemoryCheck.app
```

### Building a signed DMG

```bash
./make_dmg.sh
```

This builds the app, signs it with the hardened runtime, and packs it into a signed `MemoryCheck-<version>.dmg` with a shortcut to Applications. It needs a **Developer ID Application** certificate in your keychain; set `SIGN_ID` to choose a specific one.

To also notarize it, pass the name of a profile saved with `xcrun notarytool store-credentials`:

```bash
NOTARY_PROFILE=<profile> ./make_dmg.sh
```

Without that, macOS blocks the app the first time it's opened on another Mac.

### Regenerating the icon

The icon is drawn in code by [`Tools/make_icon.swift`](Tools/make_icon.swift):

```bash
swift Tools/make_icon.swift Resources/icon_1024.png
mkdir -p AppIcon.iconset
for s in 16 32 128 256 512; do
  sips -z $s $s Resources/icon_1024.png --out AppIcon.iconset/icon_${s}x${s}.png
  sips -z $((s*2)) $((s*2)) Resources/icon_1024.png --out AppIcon.iconset/icon_${s}x${s}@2x.png
done
iconutil -c icns AppIcon.iconset -o Resources/AppIcon.icns && rm -r AppIcon.iconset
```

## Project layout

```
Sources/MemoryCheck.swift   the whole app (SwiftUI + Mach host statistics)
Tools/make_icon.swift       renders the app icon
Resources/                  icon PNG and .icns, README screenshots
build.sh                    compiles and packages MemoryCheck.app
make_dmg.sh                 builds the signed (and optionally notarized) DMG
```

## License

[MIT](LICENSE)
