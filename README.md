<img src="assets/icon.png" width="128" alt="Kapow icon" />

# Kapow

Comic-book cursor effects for macOS. Fork of [Pointy](https://github.com/oktoeight-com/oktoeight-pointy), which is
based on [TinyHand](https://github.com/nilbuild/tinyhand).

![The click effects](docs/effects.png)

## Shortcuts

| Key | Does |
|---|---|
| **⌃⌥H** | Pointer on/off |
| **⌃⌥K** | Typewriter |
| **⌃⌥P** | Desk pet |
| **⌃⌥F** | Feed the pet |
| **⌃⌥B** | Bubble wrap |
| **⌃⌥M** | Minesweeper |
| Hold **⌥** | Draw without clicking through |

## Features

- **Pointer**: click effects that scale with click speed. Hold to charge, right-click to shoot a web.
- **Typewriter**: typewriter effects in any app. Overlay only, nothing is stored, off in password fields.
- **Desk pet**: a spider that follows the pointer. Drag, click or slingshot her.
- **Bubble wrap**: full-screen overlay, **Esc** to close.
- **Minesweeper**: floating board, the rest of the screen keeps working.

![The desk pet](docs/pet.gif)

## URL scheme

```sh
open -g kapow://done            # DONE! burst, e.g. after a long command
open -g kapow://done/SHIPPED!   # custom text
open -g kapow://typewriter      # toggle, or /on, /off
open -g kapow://pet/home        # send the pet home
```

## Build

Needs macOS 13+ and Xcode.

```sh
./scripts/build-app.sh
open dist/Kapow.app
```

Grant Accessibility when asked. Unsigned builds need it re-granted after each build.

## License

MIT. See [LICENSE](LICENSE) and [THIRD-PARTY-NOTICES.md](THIRD-PARTY-NOTICES.md).
