<img src="assets/icon.png" width="128" alt="Kapow icon" />

# Kapow

A comic-book cursor for macOS. Clicks turn into BAM, THWACK and KAPOW!

Fork of [Pointy](https://github.com/oktoeight-com/oktoeight-pointy), which is based on
[TinyHand](https://github.com/nilbuild/tinyhand).

![The click effects](docs/effects.png)

## Shortcuts

| Key | Does |
|---|---|
| **⌃⌥H** | Pointer on/off |
| **⌃⌥K** | Typewriter |
| **⌃⌥P** | Desk pet |
| **⌃⌥F** | Feed the pet a fly |
| **⌃⌥B** | Bubble wrap |
| **⌃⌥M** | Minesweeper |
| Hold **⌥** | Draw without clicking apps |

Click faster for bigger hits, hold to charge, right-click or flick the mouse to shoot a web.

## Typewriter

Every app types like a typewriter: letters slam on, Return rings the bell, Delete crosses out. It's drawn on top of the
app, so your text isn't touched or stored, and it skips password fields.

## Desk pet

An ink spider that follows your pointer, swings around and naps in a hammock under the notch. Drag her, click to wake
her, or hold and pull to slingshot her. She weaves a picture as you type.

![The desk pet](docs/pet.gif)

## Bubble wrap and Minesweeper

Bubble wrap covers the screen until you press **Esc**. Minesweeper floats over your work and only the board takes
clicks.

![Bubble wrap](docs/bubbles.png)

## URL scheme

```sh
npm run build; open -g kapow://done      # DONE! burst when the command finishes
open -g kapow://done/SHIPPED!             # custom text
open -g kapow://typewriter                # toggle (or /on, /off)
open -g kapow://pet/home                  # send the pet home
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
