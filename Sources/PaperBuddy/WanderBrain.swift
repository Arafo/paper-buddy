import simd

/// A tiny NPC brain: idle a while, stroll to a random spot near home, repeat.
/// Each character gets its own temperament (pace, patience, hoppiness) so the cast
/// doesn't move in lockstep. When the player comes close it stops and turns to look at them.
final class WanderBrain {
    private enum State {
        case idle(remaining: Float)
        case walking(to: SIMD2<Float>, giveUp: Float)
        case watching
    }

    let home: SIMD2<Float>
    private var state: State
    private let roam: Float = 2.6
    private let pace = Float.random(in: 0.45...0.75)       // fraction of full speed
    private let patience = Float.random(in: 1.2...3.5)     // typical idle time, seconds
    private let hoppiness = Float.random(in: 0...0.35)     // chance of a little hop when idling
    private let noticeDistance: Float = 1.9

    init(home: SIMD2<Float>) {
        self.home = home
        self.state = .idle(remaining: Float.random(in: 0.3...2.5))
    }

    func intent(for me: PaperCharacter, hero: PaperCharacter, world: PaperWorld, dt: Float) -> Intent {
        let toHero = hero.position - me.position
        let heroNear = simd_length(toHero) < noticeDistance

        switch state {
        case .watching:
            if !heroNear { state = .idle(remaining: patience * 0.5) }
            return Intent(face: toHero.x >= 0 ? 1 : -1)

        case .idle(let remaining):
            if heroNear { state = .watching; return Intent(face: toHero.x >= 0 ? 1 : -1) }
            let left = remaining - dt
            if left <= 0 {
                let target = world.randomClearPoint(near: home, radius: roam)
                state = .walking(to: target, giveUp: 6)
                return Intent()
            }
            state = .idle(remaining: left)
            // Now and then, an idle hop of excitement.
            let hop = dt > 0 && me.isGrounded && Float.random(in: 0...1) < hoppiness * dt * 0.5
            return Intent(jump: hop)

        case .walking(let target, let giveUp):
            if heroNear { state = .watching; return Intent(face: toHero.x >= 0 ? 1 : -1) }
            let offset = target - me.position
            let distance = simd_length(offset)
            let left = giveUp - dt
            // Arrived (or stuck against something for too long): rest a while.
            if distance < 0.25 || left <= 0 {
                state = .idle(remaining: patience * Float.random(in: 0.6...1.4))
                return Intent()
            }
            state = .walking(to: target, giveUp: left)
            // Ease off near the target so the slide-to-stop lands about on it.
            let speed = pace * min(1, distance / 0.6 + 0.3)
            return Intent(move: offset / distance * speed)
        }
    }
}
