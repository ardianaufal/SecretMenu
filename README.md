# SecretMenu

A lightweight, native macOS menu bar utility (macOS 13+) that hides cluttered menu bar icons, reveals them on **hover** or **one click**, and **auto-hides** them again once you're done.

## Features

- **Hide any menu bar icons**: Hold `⌘` (Command) and drag any icon to the left of the `|` divider.
- **Hover or one-click reveal**: Hover over the SecretMenu icon (or optionally anywhere on the menu bar) or click once to bring all hidden icons back.
- **Smart auto-hide**:
  - Stays expanded while your cursor is in the menu bar or while you're `⌘`-dragging icons.
  - Detects when you click a revealed icon so its dropdown/popover stays open while you use it.
  - Automatically hides again shortly after you finish clicking outside the menu bar or switch apps.
- **Pin mode**: Shift-click (or right-click → **Keep Expanded**) to temporarily keep icons visible while organizing them.
- **Customizable**: Choose icon style, hover delay, auto-hide timeout, divider visibility, and Launch at Login (`SMAppService`).
- **Zero dependencies & no Accessibility permissions required**: Built purely with native AppKit + SwiftUI.

## Build & Run on macOS

Requires macOS 13 (Ventura) or later and Xcode Command Line Tools (`xcode-select --install`).

```bash
# Build SecretMenu.app
./scripts/build-app.sh

# Launch it
open build/SecretMenu.app
```

To install permanently (and enable **Launch at Login**):

```bash
cp -R build/SecretMenu.app /Applications/
open /Applications/SecretMenu.app
```

Optional flags:
- `./scripts/build-app.sh --universal` — Build a universal Apple Silicon + Intel binary.
- `./scripts/build-app.sh --dmg` — Also create `build/SecretMenu.dmg`.

## Usage

1. On first launch, SecretMenu opens a quick guide and keeps your menu bar expanded.
2. Hold `⌘` and drag icons you want hidden to the **left** of the `|` divider.
3. Click **Got It** — your icons tuck away cleanly.
4. **Hover** over the SecretMenu icon or **left-click** it to reveal your icons. **Right-click** for Settings, Pin, or Quit.
