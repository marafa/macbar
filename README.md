# MacBar

A Dock and taskbar replacement for macOS 26+. [FEATURES.md](FEATURES.md) maps each feature to the code that implements it, and [FAQ.md](FAQ.md) answers common usage questions.

## Install with Homebrew

The repo is private, so Homebrew needs a GitHub token that can read it:

```bash
export HOMEBREW_GITHUB_API_TOKEN=$(gh auth token)
brew tap marafa-sugarcrm/macbar https://github.com/marafa-sugarcrm/MacBar
brew trust marafa-sugarcrm/macbar
brew install --cask macbar
```

If `brew tap` asks for a password, run `gh auth setup-git` first. Put the `export` in your shell profile so `brew upgrade` works too. Quit and delete any `make run` copy in `~/Applications` first so only one MacBar is installed.

## Build and run

Requires Xcode 26 (Swift 6.3).

```bash
make cert   # once: creates a self-signed "MacBar Local Signing" identity in your login keychain
make run    # builds, signs, installs to ~/Applications/MacBar.app and launches it
make test   # runs the MacBarCore unit tests
```

Without `make cert`, builds are signed ad-hoc. macOS then forgets the Accessibility and Screen Recording grants after every rebuild.

## Permissions

| Permission | Why |
|---|---|
| Accessibility | Required. Raise, minimize, close and zoom windows. |
| Screen Recording | Required for window titles and previews. |
| Full Disk Access | Optional. Trash item count. |
| Calendars | Optional. Upcoming events. |
| Automation | Asked on first use for track progress, emptying the Trash, and restart/shut down. |

## Layout

- `Sources/MacBarCore`: logic with no UI, unit-tested. Covers settings and presets, geometry, grouping, ordering, click routing, themes and clock math.
- `Sources/MacBar/System`: window and app model (CGWindowList + AX), private SkyLight calls (resolved with `dlsym`), window actions, permissions, hotkeys, Apple Dock control.
- `Sources/MacBar/Services`: badges, track progress, activity, Trash, sound, battery, devices.
- `Sources/MacBar/UI`: the bar panel and its views, menus, previews, calendar.
- `Sources/MacBar/Settings`: the settings store (one `defaults` key per setting) and the SwiftUI Settings window.

## Customizing

- Icons: `~/Library/Application Support/MacBar/Icons/<bundle id>.png`, `Folder.png`, `FolderDesktop.png`, `TrashEmpty.png`, `TrashFull.png` and so on.
- Timepieces: `~/Library/Application Support/MacBar/Timepieces/<name>/Timepiece.plist` with keys `Name`, `Face`, `HourHand`, `MinuteHand`, `SecondHand`, `Size`, plus the PNGs it names.
- Any setting: `defaults write com.marafa.macbar pinBottomOffset -int 8`, then relaunch MacBar.

## Uninstall

1. Turn off "Hide Apple's Dock" in Settings, which restores the Dock.
2. Quit MacBar.
3. Delete the app, or run `brew uninstall --cask macbar` (add `--zap` to remove settings too).

## Releasing

1. `make release` builds, tests and packages `dist/MacBar-<version>-<build>.{dmg,zip,sha256}`.
2. Publish them: `gh release create v<version> dist/MacBar-<version>-<build>.*`.
3. `make cask` points `Casks/macbar.rb` at the new zip. Commit and push it.
