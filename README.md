# Paper Buddy

A tiny SwiftUI + SceneKit prototype of a **paper cut-out character in a 3D diorama**: a flat, hand-cut-looking sprite that flips like a sheet of paper when it turns around, curls as it spins, and walks around a little board of paper trees with a small cast of wandering neighbours.

Runs on **macOS** (`swift run`) and the **iOS Simulator** (no Xcode project needed).

![Walking on the board](docs/walk.png)

## What's in it

- **Paper flip.** The character is two sprites back to back (the back one mirrored). Turning left/right spins the card 180° around its vertical axis in 0.16 s, so for a moment it's a sliver seen edge-on.
- **Paper curl.** During the flip a vertex shader bends the sheet: the edges trail the spin as if pushed through air, the sheet cups slightly, and the normals tilt so the lighting shades the curve. A slightly springy filter makes it overshoot and flutter flat afterwards.

  ![The flip, two frames apart](docs/flip.png)

- **Back view.** Walking away from the camera swaps to a back-facing sprite with a quick squash-turn.
- **8-frame walk cycle**, side and back. Every limb is driven from one stride angle: boots plant, slide and swing; hands swing opposite; the scarf tail flaps and the sprout sways a beat late. Change `Pose.walkFrames` for more or fewer frames.

  ![Idle plus the 8 walk frames, side and back](docs/sprite-sheet.png)

- **Juice:** walk bob, rock and lean, idle breathing, jump stretch and landing squash, a blob shadow that shrinks with height.
- **Movement feel.** Eases up to speed and slides about a third of a unit to a stop. Trees and bushes block you and you slide around them; bushes are low enough to jump onto and stand on.
- **Paper dust.** Little cut-paper clouds puff up when you set off, kick back when you turn, and ring out when you land.
- **A cast of NPCs.** Fig, Nutmeg, Volt and Bea each have their own design (ears, acorn cap, antenna, beanie; different eyes, scarves, packs and sizes) and wander around their home spot at their own pace. Come close and they stop and turn to look at you. They share the hero's movement, flip, dust and collision.

  ![The cast: idle, two walk frames, and the back view](docs/cast.png)

- **Camera** follows the character but stops before the board's edge can come into view. The limit is worked out from the view's aspect ratio, so it works in a wide Mac window and on a portrait phone.

All art is drawn procedurally with Core Graphics: every shape gets a thick white paper margin first, then is filled and inked on top. There are no image assets.

## Run it

**macOS**

```bash
swift run
```

←/→ or A/D walk · ↑/↓ or W/S move in depth · Space jump

**iOS Simulator**

```bash
scripts/build-ios-sim.sh
xcrun simctl install booted .build/ios-sim/PaperBuddy.app
xcrun simctl launch booted dev.prototype.PaperBuddy
```

Drag the on-screen stick to walk, tap **Jump**. A hardware keyboard works too. The first launch takes a few seconds while the shaders compile.

**Snapshots** (offscreen renders of idle, walking, the flip, turning away, the board edges, dust, the cast, sprite sheets, plus collision self-checks):

```bash
swift run PaperBuddy --snapshot /path/to/output
```

## Layout

| File | What it does |
| --- | --- |
| `Sources/PaperBuddy/Sprites.swift` | Procedural paper sprites: character designs (side and back, every walk frame), trees, bushes, dust, shadow, floor tile |
| `Sources/PaperBuddy/PaperCharacter.swift` | One paper character: movement, flip and curl, walk cycle, side/back turn, jump, shadow |
| `Sources/PaperBuddy/WanderBrain.swift` | NPC behaviour: idle, wander near home, turn to watch the player |
| `Sources/PaperBuddy/PaperWorld.swift` | The stage, collision, dust and camera; owns the hero and the NPCs |
| `Sources/PaperBuddy/GameView.swift`, `App.swift` | macOS app, keyboard input, snapshot mode |
| `Sources/PaperBuddy/iOSApp.swift` | iOS app, joystick and jump button, hardware keyboard |
| `scripts/build-ios-sim.sh` | Builds a simulator `.app` with `swiftc` |

Requires macOS 14+ / iOS 17+ and a recent Swift toolchain.

## License

MIT
