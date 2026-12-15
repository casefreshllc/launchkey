# LaunchKey

A tiny menu bar app that opens any app with its own global keyboard shortcut.

Calculator is set up on **⌃⌥C** (Control + Option + C) the first time you open it. Add as many other apps as you like.

## Why it's more reliable than Shortcuts

Keyboard shortcuts made in the Shortcuts app go through a background service that can be slow to wake up, or can miss the key press when some apps are in front. LaunchKey registers each hotkey directly with macOS, the same way Alfred and Raycast do. It needs no Accessibility or Input Monitoring permissions.

## Features

- Give any app its own shortcut. The shortcut opens the app, or brings it to the front if it's already open.
- Press the same shortcut again to put that app away (you can turn this off). Normally the app is hidden.
- Works with [Vorssaint](https://github.com/vorssaintapp/vorssaint-utils)'s **Auto Quit**: when Auto Quit is on, pressing the shortcut again quits the app instead of hiding it. Apps on Vorssaint's exception list are still only hidden.
- Open any of your apps from the menu bar icon too. The menu lists each app with its shortcut.
- If you pick a shortcut that another app or macOS already uses, LaunchKey tells you right away.
- Open at Login, no Dock icon, and it uses almost no memory.

## Using it

Click the ⌨ icon in the menu bar and choose **Settings…** (or press ⌘, while the menu is open).

- **Add an app:** click **+** and pick one or more apps. If you add one app, LaunchKey asks for its shortcut right away.
- **Set or change a shortcut:** click the shortcut button next to the app, then press the new combo. Use ⌘, ⌥ or ⌃ with a key. F-keys also work on their own. Press ⌫ to remove a shortcut, or Esc to cancel.
- **Remove an app:** select it and click **−**.
- **Reorder the menu:** drag apps up or down in the list.

## Install

1. Build it (below), or download `LaunchKey.zip` from Releases.
2. Drag **LaunchKey.app** into your **Applications** folder and open it.
3. In Settings, turn on **Open LaunchKey at login**.
4. Delete any old shortcuts for the same apps in the Shortcuts app so they don't clash.

If macOS says the app can't be opened because it's from an unidentified developer, right-click it, choose **Open**, then **Open** again. You only have to do this once.

## Build it yourself

You need the Xcode Command Line Tools (not full Xcode):

```bash
xcode-select --install   # once, if you haven't already
./build.sh
open build
```

Requires macOS 13 (Ventura) or later.
