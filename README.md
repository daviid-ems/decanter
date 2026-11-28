# Decanter

Play Windows games on your Mac.

Decanter is a small native macOS app that sets up and runs Windows games and programs through Wine. It uses the Game Porting Toolkit build of Wine with Apple's D3DMetal, so DirectX 11 and 12 games are translated straight to Metal.

## Features

- **One-click setup.** The Windows engine downloads and installs itself the first time you open the app.
- **Bottles.** Each bottle is its own copy of Windows. Use one per game or launcher so they never break each other.
- **Run anything.** Pick or drop an `.exe`, `.msi` or `.lnk` to run it. Shortcuts created by installers (Steam, Epic, GOG...) show up on their own, ready to play.
- **Per-bottle settings.** Windows version, MSync/ESync, AVX for Rosetta, Retina mode, DXR ray tracing and the Metal HUD.
- **Tools.** Wine configuration, Regedit, stop everything in a bottle, and the log of the last run.

## Requirements

- A Mac with Apple Silicon
- macOS 14 Sonoma or later
- Rosetta 2 (`softwareupdate --install-rosetta`)

## Build

You need Xcode 16 or later.

```sh
./scripts/build-app.sh
open build/Decanter.app
```

The app is written in SwiftUI and built with Swift Package Manager. There is no Xcode project to open.

## Where things live

Everything Decanter creates is stored in `~/Library/Application Support/Decanter`:

- `Runtimes/` holds the Windows engine.
- `Bottles/` holds one folder per bottle with its settings, its `C:` drive and its logs.

Delete that folder to start from scratch.

## What won't work

- Games with kernel-level anti-cheat (Vanguard, and many games using EAC or BattlEye).
- Anything that needs its own Windows drivers.
- Older DirectX 9 and 10 games may run slowly or show glitches.

## Credits

Decanter only puts a Mac interface on top of other people's work:

- [Wine](https://www.winehq.org), with patches by [CodeWeavers](https://www.codeweavers.com)
- [Game Porting Toolkit](https://developer.apple.com/games/game-porting-toolkit/) and D3DMetal by Apple
- macOS builds by [Gcenx](https://github.com/Gcenx/game-porting-toolkit)

Wine is licensed under the LGPL. D3DMetal is subject to Apple's Game Porting Toolkit license.

## License

Decanter's own code is released under the [MIT License](LICENSE).
