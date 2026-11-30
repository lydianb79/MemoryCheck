<p align="center">
  <img src="Resources/icon_1024.png" width="160" alt="MemoryCheck icon">
</p>

<h1 align="center">MemoryCheck</h1>

<p align="center">A tiny macOS menu bar app that shows your <b>effective free memory</b> and <b>total CPU load</b>.</p>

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

### How "effective free" is calculated

```
effective free = total RAM − (app memory + wired + compressed)
```

This matches how Activity Monitor calculates "Memory Used". Cached files and purgeable memory count as free, because macOS can reclaim them right away. The "truly free" figure is usually tiny on a Mac and isn't a useful measure on its own.

CPU % is measured from the change in the system's CPU tick counters between samples. 100% means every core is busy.

## Install

1. Download `MemoryCheck.zip` from the [latest release](../../releases/latest) and unzip it.
2. Move `MemoryCheck.app` to `/Applications`.
3. The app is ad-hoc signed rather than notarized, so macOS blocks it the first time. Either right-click it, choose **Open** and confirm, or run:
   ```bash
   xattr -dr com.apple.quarantine /Applications/MemoryCheck.app
   ```

There's no Dock icon. Quit from the popover, or press ⌘Q while it's open. To start it at login, add it in **System Settings → General → Login Items**.

Requires macOS 13 Ventura or later. The release build is for Apple silicon; on an Intel Mac, build from source.

## Build from source

You need the Xcode command line tools. No Xcode project is required.

```bash
./build.sh
open MemoryCheck.app
```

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
Resources/                  icon PNG and .icns
build.sh                    compiles and packages MemoryCheck.app
```
