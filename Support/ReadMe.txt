MacBar: test build
==================

MacBar is a taskbar for macOS that replaces the Dock. It needs macOS 26 or later and runs on Apple silicon and Intel Macs.

This build is not notarized by Apple, so macOS will warn you the first time you open it.


INSTALL

1. Drag MacBar into the Applications folder.
2. Open MacBar. macOS will say it can't verify the developer. Click Done.
3. Open System Settings > Privacy & Security. Scroll down to "MacBar was blocked" and click Open Anyway, then confirm.

   If you prefer Terminal, this does the same thing:
       xattr -dr com.apple.quarantine /Applications/MacBar.app

4. MacBar opens a welcome window. Grant these two permissions:
   - Accessibility: lets MacBar raise, minimize and close windows.
   - Screen Recording: lets MacBar show window titles and previews. Nothing is recorded.
   macOS may ask you to quit and reopen MacBar after you grant Screen Recording.

Full Disk Access (Trash item count) and Calendars (upcoming events) are optional.


USING IT

- The bar auto-hides. Push the mouse against the bottom of the screen to bring it back.
- Right-click the bar for position, size, rows and presets. Click the grid button at the left end of the bar to open the MacBar menu, which includes Settings.
- Drag the bar's inner edge to resize it. Option-drag changes the number of rows.
- To hide Apple's Dock: Settings > General > Hide Apple's Dock. This is off by default.

FAQ.md answers common questions.


UNINSTALL

1. If you turned on "Hide Apple's Dock", turn it off first. That brings the Dock back.
2. Quit MacBar from the MacBar menu.
3. Delete MacBar from Applications.
4. Optional: in Terminal, remove its settings:
       defaults delete com.marafa.macbar


UPDATES

Later test builds are signed with the same certificate, so the permissions you grant now carry over to them.
