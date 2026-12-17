<img src="assets/icon.png" width="128" alt="Kapow icon" />

# Kapow

A comic-book pointer for the Mac. A halftone glove replaces your cursor, and every click lands like a panel from a
comic. A personal fork of [Pointy](https://github.com/oktoeight-com/oktoeight-pointy) by Oktoeight, which is itself
based on [TinyHand](https://github.com/nilbuild/tinyhand).

![The click effects](docs/effects.png)

| Do this | What happens |
|---|---|
| Click | Ink ticks fly off the spot and the hand jabs |
| Double-click | A small halftone burst |
| Keep clicking, faster | Bigger bursts with words: BAM, then THWACK, then KAPOW! with focus lines |
| Click and hold still | Charges up, and lets go with a blast. The longer, the bigger |
| Flick the mouse fast | The hand shoots a web to the top of the screen and swings along |
| Right-click | Shoots a web |
| **⌃⌥H** or click the menu bar icon | Turn the pointer on or off |
| Hold **⌥** | Tap and draw without clicking your apps |

Now and then, one of the biggest hits knocks the hand into another universe for a second: pixel, noir, watercolor and
more.

Put your own words in the bursts, like SHIPPED! or a teammate's name, in Settings → Appearance → Pointer.

### Typewriter

Press **⌃⌥K**, and every app types like a typewriter. A carriage rides on a rail under the line you're typing on,
pointing up at the cursor.

| Do this | What happens |
|---|---|
| Type | The letter slams onto the page, misprinted in cyan and magenta, and ink flies off it |
| Return | The bell rings and the carriage is thrown back to the start of the line |
| Delete | The letter is crossed out |
| Stop typing | The carriage fades away after a few seconds |

Everything moves twelve drawings a second, like an animated comic. Now and then, at the end of a line, the
carriage drops into another universe for a line or two: noir, punk or 8-bit.

It's drawn over the app, so your text is never touched, and nothing you type is kept. It stays out of password
fields. It works in apps that report where the cursor is, which is most of them, Chrome and Electron apps included.
`open -g kapow://typewriter` toggles it, and `kapow://typewriter/on` and `/off` set it.

### Desk pet

Press **⌃⌥P** for an ink spider who lives on your screen. She follows the pointer: on foot when it's near, on a thread when
it's far. By herself she swings across the screen, hangs upside down from the top of it, walks a tightrope, builds webs and
jumps about on them, does backflips, dances, and sits on top of your windows. When you stop for a while she goes home to
sleep.

- **Drag her** anywhere and she stays there, hanging on a thread. Click her and she follows you again.
- **Shoot her**: press on her and hold still for a moment. She shoots out two threads, so pull her back and let go. She
  bounces off the edges of the screen and your windows, and leaves her thread behind. Move right away instead and you
  just pick her up.
- **Wake her** when she's asleep: click her. The first click only gets a grumble.
- **Feed her** with **⌃⌥F**, which lets a fly go at the pointer. She pounces on it, reels it in, drops on it from above or
  swings through it. Let a few go and she may build a web to catch them in. She gets rounder the more she eats.
- **Type**, and she weaves a picture along with your keys, a stitch at a time, out of one long thread. You find out what it
  is as you go. Once it's finished it pops into colour, then she pulls the end, it all comes undone and she eats the
  thread. She only knows how many keys you press, not which ones.
- **Circle her** with the pointer and she gets dizzy.
- **Set off a big hit** nearby and she runs.

**Her home** is a hammock below the notch, or below the middle of the menu bar on a screen without one. She builds it
herself over a few visits: first something to lie in, then the web around it, then flags and a lamp that's on when she's in.
When she's full, she wraps up the flies she catches and hangs them there for later. Sometimes she climbs into the notch and
looks out of it upside down. It goes see-through when you move the pointer over it, and clicks go through it. Press **⌃⌥P**
again and she takes it all in with her. `open -g kapow://pet/home` sends her there for a visit.

![Her home](docs/home.png)

She works with the pointer off too. Only clicks on her go to her, the rest of the screen works as always. Her size, her
energy and her home are in the settings.

![The desk pet](docs/pet.gif)

![Some of what she weaves](docs/weaving.png)

### Bubble wrap

Press **⌃⌥B** to cover the screen in bubble wrap. Click to pop, drag to run over a line, hold to blast a patch, and
right-click to run along a row. Gold ones take their neighbours with them. Popped bubbles are see-through, so you can
keep an eye on what you're waiting for. Your apps get no clicks until you press **Esc**.

![Bubble wrap](docs/bubbles.png)

### Minesweeper

Press **⌃⌥M** for a board over whatever you're doing. Only the board takes clicks, so you can keep working. Drag it by its
top.

- **Right-click or hold** a tile to flag it. Control-click works too.
- **Click a number** with all its flags around it to open the rest.
- **Click the spider's face** or press space for a new game, and **1**, **2** or **3** for easy, normal or hard.
- **Esc** closes it.

If the desk pet is out, she sits on top of the board and watches.

![Minesweeper](docs/minesweeper.png)

### When the wait is over

End a command with this:

```sh
npm run build; open -g kapow://done
```

It bursts DONE! across the screen, and closes the bubble wrap. `kapow://done/SHIPPED!` says something else.

### Settings

The hand floats at the pointer like a cursor. To hold it on a stick from the bottom of the screen, as in TinyHand, turn
that on in Settings → Appearance → Pointer.

Clicks work as usual in your apps. Effects can be resized or turned off in Settings → Appearance → Pointer. With the
system's Reduce Motion setting on, they stay small. Share your whole screen, not one window, for others to see it.
Everything else works as in Pointy: see its README.

## Build

Needs macOS 13 or later and Xcode.

```sh
./scripts/build-app.sh
open dist/Kapow.app
```

Allow **Accessibility** when asked. Without a signing certificate, macOS asks again after every build: remove the old
Kapow from the Accessibility list and add it again.

- `Sources/Kapow/ComicFX.swift` has the effects: the levels, words, colours and timing.
- `scripts/make-comic-hands.py` prints the gloves; change `HANDS` for new colours.
- `scripts/make-sounds.py` makes the sounds.
- `Kapow --comic-test out.png` renders every effect frame by frame.

## License

MIT. See [LICENSE](LICENSE) and [THIRD-PARTY-NOTICES.md](THIRD-PARTY-NOTICES.md). Not affiliated with Pokey, Marvel or
Sony.
