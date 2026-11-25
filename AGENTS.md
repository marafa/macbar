# AGENTS.md

MacBar: a Dock and taskbar replacement for macOS 26+. Swift 6, SwiftPM + Makefile, no Xcode project.

## Build and test

- Requires Xcode 26+. The app target uses SwiftUI macros, which ship only with Xcode; Command Line Tools alone can't build it.
- `make cert`: run once. It creates the self-signed "MacBar Local Signing" identity.
- `make run`: builds, signs, installs to `~/Applications/MacBar.app` and relaunches it.
- `make test`: core tests only (swift-testing). These run without Xcode.
- Never ship ad-hoc-signed builds. macOS drops the Accessibility and Screen Recording grants on every rebuild unless the signing identity stays the same.

## Layout

- `Sources/MacBarCore`: pure logic with no AppKit/AX (settings, layout, ordering, click routing, window filtering). All tests live here.
- `Sources/MacBar`: the app. `System/` covers CGWindowList, AX and SkyLight; then `UI/`, `Settings/`, `Services/`.
- `Sources/MacBar/System/Private.swift`: the only place private APIs are called. Resolve them with `dlsym` and never link them, so a missing symbol disables one feature instead of crashing.

## Rules

- Logic that decides behaviour goes in MacBarCore as a pure function with a test. The app target can't be unit-tested.
- Settings: one `defaults` key per setting, domain `com.marafa.macbar`.
- Every usage question the user asks gets an entry in `FAQ.md`. `FEATURES.md` maps each feature to its code; update it when features change.
- Keep code comments short. Rationale goes in the commit message.
- Ask before pushing. Commit locally freely.

## Window model gotchas

- CGWindowList decides which windows exist; AX supplies actions and focus. CG coordinates have their origin at the primary screen's top-left; AppKit's is at the bottom-left.
- Hidden apps' windows vanish from both CG and AX. `AppsModel.lastWindows` keeps them on their bar.
- The remote-token AX scan also returns ordered-out windows (Electron apps and Teams keep hidden ones). `WindowFilter` drops a window that is on no Space and not minimized.
- Match screens by `displayID`, never by `NSScreen` identity, because instances get replaced after sleep or a display change.
- Debug: `/usr/bin/log stream --level debug --predicate 'subsystem == "com.marafa.macbar"'`. Use the full path, because zsh has a `log` builtin.

## Releasing

1. Start from a clean tree, then run `make release`. It tests, builds universal, signs, and writes `dist/MacBar-<version>-<build>.{dmg,zip,sha256}`. The version comes from `Support/Info.plist`; the build number is `git rev-list --count HEAD`.
2. Publish: `gh release create v<version> dist/MacBar-<version>-<build>.*`.
3. `make cask` points `Casks/macbar.rb` at the new zip. Then commit and push. The repo is private, so the cask downloads through the GitHub API with `HOMEBREW_GITHUB_API_TOKEN`. The app isn't notarized; the cask removes quarantine after install.
