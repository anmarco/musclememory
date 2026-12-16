# MuscleMemory

**English** · [Português](README.pt-BR.md)

Linux habits on the Mac, for people who switched systems but not muscle memory.

A free, open source menu bar app. Every behavior is opinionated: it follows the defaults of where you came from, without dozens of knobs, and the app makes sure it doesn't fight macOS. The interface follows the system language: Portuguese or English.

## libinput-style trackpad

The first module makes the Mac trackpad behave like Linux (libinput). It:

1. **Adjusts macOS itself** through a setup assistant: turns off the native gestures that conflict and offers useful options for people coming from Linux. Includes "Revert Everything".
2. **Implements libinput-style taps** by reading the trackpad directly through MultitouchSupport.framework:

| Gesture | Result |
|---|---|
| tap | click |
| tap, tap | double click (selects word) |
| tap, tap, tap | triple click (selects line) |
| two-finger tap | right click |
| three-finger tap | middle click |
| tap, then tap-and-drag | drag (move selected text, files, windows) |
| tap, tap, then tap-and-drag | word-by-word selection |

Timings and thresholds follow libinput's defaults and are not configurable. The options are the same ones libinput/GNOME offer:

- **Multi-finger tap:** 2 fingers = right and 3 = middle (default), or the other way around.
- **Tap-and-drag:** on by default.
- **Drag lock:** off, timeout (300 ms), or sticky (released only by a new tap).
- **Disable while typing:** 200 ms after a key press, 500 ms while typing. Shortcuts with ⌘, ⌃ or ⌥ don't count.

To avoid fighting macOS:

- A second finger during a drag releases the button immediately, so scrolling, swipes and pinch work normally.
- Contacts that don't count as taps: a **thumb** resting in the bottom strip (15% of the height) while another finger is down, a **palm** on the sides (8% of the width) or too large, and fingers that were already **resting** when another one landed.
- The assistant fixes the conflicting macOS gestures (Tap to click, three-finger Look up, native dragging and Smart zoom). If any is turned back on, the menu tells you.
- While macOS's "Tap to click" is still active (it only turns off for good after logging out), its clicks are dropped so each tap doesn't become two clicks.

## Middle-click paste

Like X11's primary selection: selecting text (dragging, double or triple click, Shift + arrows or ⌘A) keeps it in a selection separate from the clipboard, and the middle button (or a three-finger tap) pastes it into the text field under the pointer. Turn it on and off in Settings; it's on by default, as in GNOME.

- The selection is read through Accessibility, without ⌘C: selecting never touches the macOS clipboard. Apps that don't report their selection to macOS (such as VS Code) don't feed the primary selection.
- Outside text fields (links, tabs) the middle click goes through to the app as usual.
- Apps that already paste on middle click by themselves (iTerm2, Ghostty, kitty, Alacritty, WezTerm, XQuartz) get the click untouched.
- Pasting inserts the text through Accessibility. Where that doesn't work (Terminal, for example), the app uses ⌘V and puts the previous clipboard contents back right after, marked as transient for clipboard managers.

## Next steps

Ideas for other habits, each as a module you can turn on and off:

- separate scroll direction for mouse and trackpad
- Alt + drag to move windows, Alt + right button to resize
- Home/End going to the start and end of the line
- cedilla (ç) with `'` + `c` on US International
- Alt-Tab across all windows and swapping modifier keys (worth checking [AltTab](https://github.com/lwouis/alt-tab-macos) and Karabiner-Elements first)

## Install

Download from [Releases](https://github.com/anmarco/musclememory/releases) `MuscleMemory-X.Y.Z-arm64.zip` (Apple Silicon) or `MuscleMemory-X.Y.Z-x86_64.zip` (Intel); both need macOS 14+. Unzip it and move the app to `/Applications`.

The app is not notarized by Apple (ad-hoc signature), so macOS blocks it on first launch. Remove the quarantine flag:

```sh
xattr -dr com.apple.quarantine /Applications/MuscleMemory.app
```

Since the signature changes with every release, macOS asks for the **Accessibility** permission again after each update: remove the old entry in System Settings › Privacy & Security › Accessibility and add it again.

## Build

Only needs the Command Line Tools. No SwiftPM or Xcode.

```sh
scripts/make-signing-cert.sh   # once: local certificate to sign the app
scripts/build.sh               # builds into build/ (use "release" to optimize)
scripts/build.sh test          # runs the tests and checks translations
MM_ARCH=x86_64 scripts/build.sh release   # Intel build
open build/MuscleMemory.app
```

On first launch the assistant opens by itself. Grant **Accessibility** permission, click **Fix Conflicts** and log out once, so macOS's "Tap to click" turns off for good.

To see what the engine decides: `/usr/bin/log stream --predicate 'subsystem == "io.github.anmarco.musclememory"'` (the full path matters in zsh, where `log` is a builtin). In "Debug Touches", each contact is drawn in the color of its classification (finger, thumb, resting, palm).

`build/mtspike` prints raw touches, for diagnostics. With `--engine`, it runs the engine in the terminal.

## Contributing

`main` only takes changes through pull requests, and the CI (build, tests and translation check) must pass. To publish a release, tag a commit on `main`:

```sh
git tag v0.2.0 && git push origin v0.2.0
```

The release workflow builds the app with that version, and publishes the zips (Apple Silicon and Intel) and their SHA-256 on the Releases page.

## Structure

- `Sources/CMultitouch`: C shim that loads the private framework via `dlopen`.
- `Sources/TouchEngine`: state machine (`TapStateMachine`, pure and tested logic), event emission and event tap.
- `Sources/MiddlePaste`: middle-click paste (primary selection).
- `Sources/SystemSettings`: system settings used by the assistant.
- `Sources/MuscleMemory`: SwiftUI menu bar app.
- `Resources/*.lproj`: translations. UI strings in the code are in Portuguese and serve as keys; `scripts/check-strings.py` makes sure each one has an English translation.
- `Tests/`: state machine cases.

**Warning:** MultitouchSupport is private. A macOS update may break touch reading; that part is isolated in `MultitouchBridge.swift`.

## License

[GPL-3.0](LICENSE). MultitouchSupport.framework ships with macOS and falls under the GPL's system library exception.
