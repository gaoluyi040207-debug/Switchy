# Switchy

A menu bar app for macOS 26 and later that opens pie menus with a keyboard shortcut.

| Menu | Default shortcut | What it does |
|---|---|---|
| Switcher | ⌃⌥S | Switches to a running app |
| Launcher | ⌃⌥L | Opens your apps, folders and files |
| Controller | ⌃⌥C | Sends keyboard shortcuts to the frontmost app |
| Music | ⌃⌥M | Controls Apple Music, Spotify or Doppler |

Every shortcut is Control and Option plus the first letter of the menu. You can change them in Settings.

VoiceOver uses Control and Option for its own commands, and window managers such as Rectangle and Magnet use some of the same letters. If you use one of these, choose other shortcuts.

In an open menu: Tab, ⇧Tab and the arrow keys move, Return or Space chooses, Esc closes, and `,` opens Settings.

## Permissions

- **Accessibility**: needed by the Controller to send shortcuts. Also lets the Switcher restore minimised windows.
- **Automation**: macOS asks the first time the Music menu talks to your player.
- **Downloads folder**: macOS asks at first launch, because Downloads is one of the Launcher's starting items.

## Build and test

The Xcode project is generated from `project.yml` with [XcodeGen](https://github.com/yonaskolb/XcodeGen).

To sign it with your own Apple developer team, create `Local.xcconfig` next to `project.yml` first:

```
DEVELOPMENT_TEAM = YOUR_TEAM_ID
```

Then:

```bash
xcodegen generate
xcodebuild -project Switchy.xcodeproj -scheme Switchy -destination platform=macOS test
```

Some tests bring other apps to the front or change your music player for a moment, so they run only when asked:

```bash
TEST_RUNNER_SWITCHY_LIVE=1 xcodebuild -project Switchy.xcodeproj -scheme Switchy -destination platform=macOS test -only-testing:SwitchyTests/LiveTests
```

Settings are stored in `~/Library/Application Support/Switchy/config.json`.

## Licence

[MIT](LICENSE)
