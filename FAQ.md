# MacBar FAQ

## How do I turn off window previews?

Settings > Apps > turn off **Show window previews on hover**. The same section has a slider for how long to hover before a preview appears.

## Does MacBar auto-hide?

Yes, by default. The bar slides away and comes back when you push the mouse against the edge it sits on. To change it, use any of these:

- Settings > General > Behavior > **Automatically hide and show the bar**, with a hide-delay slider
- Right-click the bar > **Auto-hide**
- Middle-click the bar

## Can I resize the bar with the mouse?

Yes. Drag the bar's inner edge, the one facing the middle of the screen (the top edge of a bottom bar). The cursor changes to a resize arrow when you're on it.

- **Drag** makes the bar and its icons bigger or smaller, from Small to Huge, and sets Size to Custom.
- **Option-drag** changes the number of rows (1–5).

You can also set the size and rows in Settings > General > Size or from the bar's right-click menu.

## Why does MacBar ask for permissions every time it starts, even though I granted them?

macOS ties Accessibility and Screen Recording grants to the app's code signature. An ad-hoc signed build gets a new signature every time it's rebuilt, so macOS treats each build as a new app. The old grants stay switched on in System Settings but no longer apply.

Fix it once:

```bash
make cert
tccutil reset Accessibility com.marafa.macbar
tccutil reset ScreenCapture com.marafa.macbar
make run
```

Then grant Accessibility and Screen Recording again. From then on, builds are signed with the same local certificate and the grants survive rebuilds. Check with `codesign -dr - ~/Applications/MacBar.app`: it should show `certificate leaf`, not `cdhash`.

## Permissions show an orange circle with "!" even though they're granted

That's the same signature problem as the previous question. The toggle you see in System Settings belongs to an older build. Follow the steps above.

After granting Screen Recording, macOS may ask you to quit and reopen MacBar before the grant takes effect.

## The bar covers part of other apps' windows

macOS only lets Apple's own Dock reserve screen space, so maximized windows can slide under any other bar. You have two options:

- **Auto-hide** (the default). The bar is only there when you call it.
- **Keep windows from going under the bar**, in Settings > General > Behavior. MacBar moves overlapping windows beside the bar, or shrinks them if moving isn't enough. It skips full-screen windows and waits until you finish dragging a window. It only applies while auto-hide is off.

## I have dozens of Chrome tabs and MacBar shows nothing for Chrome

MacBar lists windows, not tabs. 50 tabs in 24 windows show up as 24 entries.

If Chrome shows no windows at all, Accessibility isn't really granted. See the permissions questions above.

When there isn't room for every window, apps with the most windows are grouped first. Their windows collapse into one tile, and clicking it lists every window. Without Screen Recording, each entry is labelled with the app name instead of the page title.

## How do I group several windows or instances of one app (e.g. iTerm) into one tile?

Several processes of the same app always share one tile.

To put all of an app's windows on one tile too, do either of these:

- Right-click its tile > **Group Windows into One Tile**
- Settings > Apps > tick **Group** next to the app

To group every app, set Settings > Apps > **Window grouping** to **Always**. The default, **Automatic**, groups only when the bar runs out of room.

## I have several monitors but the bar only shows on one

Settings > General > Displays > **Show on** picks where the bar appears. Set it to **All screens** (the default) to get a bar on every monitor. Each bar lists only the windows on its own screen; turn on **Mirror mode** to show every app on every bar.

## What happens when I click a grouped tile?

Settings > Apps > **Clicking a grouped tile** sets this:

- **Opens its only window, or lists several** (default): with one window, the click brings that window up. With more, it shows the window list.
- **Always lists its windows**
- **Brings the app forward**: the same as clicking its Dock icon.

With **Clicking the active app hides it** on, clicking a one-window tile that's already in front hides the app.

## Why isn't Finder in the bar?

Finder's desktop doesn't count as a window. On each monitor's bar, Finder shows up only when a Finder window is open on that monitor. With no Finder windows open, it appears only on the main screen's bar.

To open a Finder window from the bar:

- **Trash** item > **Open Trash** opens a Finder window. Use ⌘↑ to go up from there.
- ⌘-click any app tile to show that app in Finder.
- Add folders to Favorites. Clicking one opens it in Finder.
- Pin Finder itself as a favorite: Settings > Favorites > **Add…**, then choose `/System/Library/CoreServices/Finder.app`.

Outside the bar, ⌥⌘Space opens a Finder search window, or click the desktop and press ⌘N.

## Where is the favorites area of the bar?

It's at the start of the bar: the left end on a horizontal bar, the top on a vertical one. It sits just after the MacBar menu button, before the app tiles. When it's empty it takes up no space, but you can still drop onto it.

To add favorites:

- Settings > Favorites > **Add…**
- Drag files, folders or apps onto the bar just after the MacBar menu button
- Drag an app tile there
- In Finder, Services > **Add to MacBar Favorites**

Drag a favorite to reorder it, and remove favorites in Settings > Favorites.

## Can favorites go in the MacBar menu instead of the bar?

Yes. In Settings > Favorites > **Show favorites in**, choose:

- **The bar** (the default)
- **The MacBar menu**: favorites appear in a **Favorites** submenu, just after **Applications**. Folders open as submenus.
- **Both**

Dragging files onto the start of the bar still adds them as favorites, wherever favorites are shown.

## Can I change the MacBar menu button's icon?

Yes. Go to Settings > Status Items > **Menu button icon** and pick one of these:

- One of the built-in symbols
- **SF Symbol…**: type any symbol name from Apple's free SF Symbols app, for example `globe`
- **Image file…**: choose a PNG, PDF, SVG or other image. MacBar uses the file where it is, so don't move or delete it afterwards.

The Apple logo isn't one of the built-in choices. Apple's trademark rules don't allow apps to use it as their own icon. On your own Mac you can type `apple.logo` in the SF Symbol field. MacBar loads the symbol from macOS, and nothing is bundled with the app.

## Does MacBar support virtual desktops (Spaces)?

Yes. The desktop switcher sits on the right of each bar and shows one numbered box per desktop on that monitor. The current desktop is highlighted.

- **Click a number** to switch to that desktop.
- **Right-click** for Mission Control, which is where you add and remove desktops, and a shortcut to the keyboard settings.
- Turn it off in Settings > Status Items > **Desktop switcher**.

The numbers count across all monitors, the same way macOS's "Switch to Desktop N" shortcuts do.

macOS has no public way for apps to switch desktops, so MacBar does it in one of these ways, in this order:

1. It presses ⌃1, ⌃2 and so on. These shortcuts only work once you turn them on. Add the desktops in Mission Control first, then go to System Settings > Keyboard > Keyboard Shortcuts > Mission Control and turn on **Switch to Desktop N**. This is the fastest and most reliable way.
2. It brings up a window that's on that desktop. macOS then switches there.
3. It presses ⌃← or ⌃→ until it reaches the desktop. Each step animates.

To remove a desktop, open Mission Control (or right-click the switcher > **Mission Control**). Move the pointer to the strip of desktops at the top of the screen, hold Option, and click the **×** on the desktop you want to remove. Its windows move to another desktop.

MacBar itself can't create desktops, remove them or move windows between them. Recent macOS versions block that for other apps unless System Integrity Protection is turned off.

Settings > General > Displays > **Show only apps on the current Space** limits the app tiles to the desktop you're on.

## Can I install MacBar with Homebrew?

Yes:

```bash
export HOMEBREW_GITHUB_API_TOKEN=$(gh auth token)
brew tap marafa-sugarcrm/macbar https://github.com/marafa-sugarcrm/MacBar
brew trust marafa-sugarcrm/macbar
brew install --cask macbar
```

The repo is private, so the token must belong to someone with access. Without it the download fails with `401`. Update with `brew upgrade --cask macbar`.
