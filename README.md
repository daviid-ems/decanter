# Decanter

A simple Mac app to play Windows games.

It runs them through Wine, using the Game Porting Toolkit build that comes with Apple's D3DMetal, so DirectX 11 and 12 games go straight to Metal. The first time you open it, it downloads that engine for you.

Games live in bottles. Each bottle is its own little Windows, so I usually make one per game or launcher. Drop an exe, msi or lnk on a bottle to run it. Installers like Steam or Epic leave shortcuts behind, and those show up in the bottle ready to play.

Each bottle also has a few settings: Windows version, MSync or ESync, AVX for Rosetta, Retina mode, ray tracing and the Metal HUD if you want to see your FPS. There are buttons for winecfg, regedit, stopping everything and reading the log when something doesn't start.

## Building

You need an Apple Silicon Mac on macOS 14 or newer, Rosetta and Xcode 16.

```sh
./scripts/build.sh
open build/Decanter.app
```

Everything the app creates goes to `~/Library/Application Support/Decanter`. Delete that folder if you want to start over.

## Wine builds

The DXVK engine uses Wine built from CodeWeavers' published CrossOver source. The recipe is in `wine/` and runs on GitHub Actions (Build Wine CX runtime), so anyone can build it themselves.

## What doesn't work

Games with kernel anticheat won't run, and anything that needs its own drivers won't either. Older DX9 and DX10 games can be slow.

## Thanks

All the hard work is done by [Wine](https://www.winehq.org), [CodeWeavers](https://www.codeweavers.com), Apple's [Game Porting Toolkit](https://developer.apple.com/games/game-porting-toolkit/), the macOS builds from [Gcenx](https://github.com/Gcenx/game-porting-toolkit) and the build recipe from [wine-cross](https://github.com/peterkmet/wine-cross). Wine is LGPL and D3DMetal falls under Apple's license.

The code in this repo is MIT, see [LICENSE](LICENSE).
