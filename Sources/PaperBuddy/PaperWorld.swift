import CoreGraphics
import SceneKit
import simd

struct InputState {
    var left = false, right = false, up = false, down = false
    var jump = false   // edge-triggered: true only on the frame the key was pressed
}

/// A tiny diorama: a paper board with paper trees and bushes, the player's character, and a
/// few NPCs wandering about. Owns the stage, collision, dust and camera; each character's
/// look and animation lives in `PaperCharacter`.
final class PaperWorld {
    let scene = SCNScene()
    let cameraNode = SCNNode()

    /// A circular footprint on the floor that blocks walking. Low ones can be jumped over.
    private struct Obstacle { var center: SIMD2<Float>; var radius: Float; var height: Float }
    private var obstacles: [Obstacle] = []

    /// One paper dust puff from a fixed pool of billboarded cards.
    private struct Puff {
        let node: SCNNode
        var velocity = SIMD3<Float>(repeating: 0)
        var age: Float = 0
        var life: Float = 0
        var size: Float = 0
        var alive = false
    }
    private var puffs: [Puff] = []
    private var nextPuff = 0

    private var cameraFocus = SIMD3<Float>(0, 0, 0)

    private(set) var hero: PaperCharacter!
    private(set) var npcs: [(character: PaperCharacter, brain: WanderBrain)] = []
    var allCharacters: [PaperCharacter] { [hero] + npcs.map(\.character) }
    static let shadowImage = SpriteFactory.shadow()

    // Tuning
    private let stageHalf = SIMD2<Float>(9, 5)
    private let frontApron: Float = 4                     // non-walkable board in front of the stage
    private let cameraOffset = SIMD3<Float>(0, 2.6, 7.2)   // from the focus point
    private let lookHeight: Float = 0.9
    private let fieldOfViewDegrees: CGFloat = 60

    /// Width / height of the view showing the scene; the views keep it up to date.
    var viewAspect: Float = 16.0 / 9.0

    init() {
        buildStage()
        buildCharacters()
        buildDust()
        buildCamera()
        update(dt: 0, input: InputState())
    }

    // MARK: Scene construction

    /// Cut-out materials: flat-ish lighting and alpha-tested edges so the transparent
    /// parts of the sprite neither render nor write depth.
    private static func cardMaterial(_ image: CGImage?) -> SCNMaterial {
        let m = SCNMaterial()
        configure(m, image)
        return m
    }

    static func configure(_ m: SCNMaterial, _ image: CGImage?) {
        m.diffuse.contents = image
        m.lightingModel = .lambert
        m.isDoubleSided = false
        m.shaderModifiers = [.fragment: "if (_output.color.a < 0.5) discard_fragment();"]
    }

    private func buildStage() {
        scene.background.contents = CGColor(red: 0.62, green: 0.83, blue: 0.96, alpha: 1)

        // Board the diorama sits on: one unit of margin around the walkable area, plus a
        // grass strip in front (`frontApron`) so the camera always hangs over the board.
        let boardLength = stageHalf.y * 2 + 2 + frontApron
        let board = SCNBox(width: CGFloat(stageHalf.x * 2 + 2), height: 0.5,
                           length: CGFloat(boardLength), chamferRadius: 0.05)
        let top = SCNMaterial()
        top.diffuse.contents = SpriteFactory.floorTile()
        top.diffuse.wrapS = .repeat
        top.diffuse.wrapT = .repeat
        // One checker tile = 2×2 units.
        top.diffuse.contentsTransform = SCNMatrix4(simd_float4x4(diagonal: SIMD4<Float>(stageHalf.x + 1, boardLength / 2, 1, 1)))
        top.lightingModel = .lambert
        let side = SCNMaterial()
        side.diffuse.contents = CGColor(red: 0.86, green: 0.74, blue: 0.56, alpha: 1)
        side.lightingModel = .lambert
        board.materials = [side, side, side, side, top, side]
        let boardNode = SCNNode(geometry: board)
        boardNode.simdPosition = SIMD3(0, -0.25, frontApron / 2)
        scene.rootNode.addChildNode(boardNode)

        // Meadow the board sits on, so distant corners show ground instead of sky underneath.
        let meadow = SCNPlane(width: 400, height: 400)
        let meadowMaterial = SCNMaterial()
        meadowMaterial.diffuse.contents = CGColor(red: 0.42, green: 0.66, blue: 0.34, alpha: 1)
        meadowMaterial.lightingModel = .lambert
        meadow.materials = [meadowMaterial]
        let meadowNode = SCNNode(geometry: meadow)
        meadowNode.eulerAngles.x = -.pi / 2
        meadowNode.position = SCNVector3(0, -0.5, 0)
        scene.rootNode.addChildNode(meadowNode)

        // Paper scenery — all cut-outs facing the camera, just like the hero.
        let tree = SpriteFactory.tree()
        let bush = SpriteFactory.bush()
        let trees: [(Float, Float, Float)] = [(-6.5, -3.5, 1.3), (-2.5, -4.2, 1.0), (3.5, -3.8, 1.2), (7.0, -2.5, 1.1), (-8.0, 1.5, 0.9)]
        for (x, z, s) in trees {
            addCutout(image: tree, size: CGSize(width: 2.0 * CGFloat(s), height: 3.0 * CGFloat(s)), at: SIMD3(x, 0, z))
            obstacles.append(Obstacle(center: SIMD2(x, z), radius: 0.3 * s, height: .infinity))   // the trunk
        }
        let bushes: [(Float, Float)] = [(-4.5, -1.5), (1.0, -2.5), (5.5, 0.5), (-1.5, 3.5), (6.5, 3.8)]
        for (x, z) in bushes {
            addCutout(image: bush, size: CGSize(width: 1.4, height: 0.875), at: SIMD3(x, 0, z))
            obstacles.append(Obstacle(center: SIMD2(x, z), radius: 0.6, height: 0.6))             // jumpable
        }

        // Lighting: soft ambient + a key light from the upper-front-left.
        let ambient = SCNNode()
        ambient.light = SCNLight()
        ambient.light!.type = .ambient
        ambient.light!.intensity = 650
        scene.rootNode.addChildNode(ambient)

        let sun = SCNNode()
        sun.light = SCNLight()
        sun.light!.type = .directional
        sun.light!.intensity = 650
        sun.eulerAngles = SCNVector3(-0.9, -0.5, 0)
        scene.rootNode.addChildNode(sun)
    }

    private func addCutout(image: CGImage, size: CGSize, at p: SIMD3<Float>) {
        let plane = SCNPlane(width: size.width, height: size.height)
        let m = Self.cardMaterial(image)
        m.isDoubleSided = true
        plane.materials = [m]
        let node = SCNNode(geometry: plane)
        node.simdPosition = p + SIMD3(0, Float(size.height) / 2, 0)
        scene.rootNode.addChildNode(node)
    }

    /// The player in the middle, and the cast spread around the board, each with a home
    /// they wander around.
    private func buildCharacters() {
        hero = PaperCharacter(design: .hero, at: SIMD2(0, 0), in: scene)
        let homes: [SIMD2<Float>] = [SIMD2(-5.5, 2.5), SIMD2(3.0, 2.5), SIMD2(-3.0, -2.6), SIMD2(5.8, -1.0)]
        for (design, home) in zip(CharacterDesign.cast, homes) {
            let npc = PaperCharacter(design: design, at: home, facingRight: home.x < 0, in: scene)
            npcs.append((npc, WanderBrain(home: home)))
        }
    }

    private func buildCamera() {
        let camera = SCNCamera()
        camera.projectionDirection = .horizontal  // same width framing in portrait and landscape
        camera.fieldOfView = fieldOfViewDegrees
        camera.zNear = 0.1
        camera.zFar = 100
        cameraNode.camera = camera
        scene.rootNode.addChildNode(cameraNode)
    }

    // MARK: Simulation

    func update(dt: Float, input: InputState) {
        hero.update(dt: dt, intent: Intent(input), world: self)
        for npc in npcs {
            let intent = npc.brain.intent(for: npc.character, hero: hero, world: self, dt: dt)
            npc.character.update(dt: dt, intent: intent, world: self)
        }

        // Camera lazily follows the hero, slightly behind and above, but never far enough to see past the board.
        let desired = clampedFocus(SIMD3(hero.position.x, 0, hero.position.y * 0.6))
        cameraFocus += (desired - cameraFocus) * (dt == 0 ? 1 : min(1, dt * 4))
        cameraNode.simdPosition = cameraFocus + cameraOffset
        cameraNode.simdLook(at: cameraFocus + SIMD3(0, lookHeight, 0))

        updateDust(dt: dt)
    }

    // MARK: Debug probes (used by the snapshot self-checks)

    var debugPosition: SIMD2<Float> { hero.position }

    /// Smallest gap between any character and any footprint it can't currently pass (negative = overlap).
    var debugObstacleClearance: Float {
        allCharacters.flatMap { c in
            obstacles.filter { c.height < $0.height - 0.01 }
                .map { simd_length(c.position - $0.center) - ($0.radius + c.radius) }
        }.min() ?? .infinity
    }

    /// Smallest gap between any two characters (negative = overlap).
    var debugCharacterClearance: Float {
        let cs = allCharacters
        var worst = Float.infinity
        for i in cs.indices { for j in cs.indices where j > i {
            worst = min(worst, simd_length(cs[i].position - cs[j].position) - (cs[i].radius + cs[j].radius))
        } }
        return worst
    }

    // MARK: Collision

    /// Top of whatever is underfoot: a low obstacle whose footprint the character's centre is over
    /// (with a little leeway so a near-miss lands on it rather than being shoved aside), or the floor.
    func groundLevel(at p: SIMD2<Float>, radius: Float) -> Float {
        obstacles
            .filter { $0.height.isFinite && simd_length(p - $0.center) < $0.radius + radius * 0.5 }
            .map(\.height)
            .max() ?? 0
    }

    /// Pushes a character out of any footprint (and any other character) it overlaps and drops
    /// the part of its velocity heading into it, so it slides around things instead of stopping
    /// dead. Also keeps it on the walkable area.
    func resolveCollisions(for c: PaperCharacter) {
        var p = c.position
        func pushOut(from center: SIMD2<Float>, minDistance: Float) {
            let offset = p - center
            let distance = simd_length(offset)
            guard distance < minDistance else { return }
            let normal = distance > 1e-4 ? offset / distance : SIMD2(0, 1)
            p = center + normal * minDistance
            let into = simd_dot(c.velocity, normal)
            if into < 0 { c.velocity -= normal * into }
        }
        for o in obstacles where c.height < o.height - 0.01 {   // standing on top doesn't collide
            pushOut(from: o.center, minDistance: o.radius + c.radius)
        }
        for other in allCharacters where other !== c {
            pushOut(from: other.position, minDistance: other.radius + c.radius)
        }
        if abs(p.x) > stageHalf.x { p.x = simd_clamp(p.x, -stageHalf.x, stageHalf.x); c.velocity.x = 0 }
        if abs(p.y) > stageHalf.y { p.y = simd_clamp(p.y, -stageHalf.y, stageHalf.y); c.velocity.y = 0 }
        c.setPosition(p)
    }

    /// A random spot within `radius` of `center` that's on the stage and clear of scenery.
    func randomClearPoint(near center: SIMD2<Float>, radius: Float) -> SIMD2<Float> {
        for _ in 0..<12 {
            let angle = Float.random(in: 0..<(2 * .pi)), r = radius * sqrt(Float.random(in: 0...1))
            let p = center + SIMD2(cos(angle), sin(angle)) * r
            guard abs(p.x) < stageHalf.x - 0.5, abs(p.y) < stageHalf.y - 0.5 else { continue }
            if obstacles.allSatisfy({ simd_length(p - $0.center) > $0.radius + 0.7 }) { return p }
        }
        return center
    }

    // MARK: Dust

    private func buildDust() {
        let image = SpriteFactory.dustPuff()
        for _ in 0..<64 {
            let plane = SCNPlane(width: 1, height: 1)
            let m = Self.cardMaterial(image)
            m.lightingModel = .constant
            m.isDoubleSided = true
            plane.materials = [m]
            let node = SCNNode(geometry: plane)
            node.constraints = [SCNBillboardConstraint()]
            node.isHidden = true
            scene.rootNode.addChildNode(node)
            puffs.append(Puff(node: node))
        }
    }

    /// Spawns puffs at a character's feet. With a direction they fan out around it;
    /// without one they spread evenly in a ring.
    func spawnDust(at feet: SIMD3<Float>, count: Int, toward direction: SIMD2<Float>?, spread: Float, speed: Float) {
        for i in 0..<count {
            let angle: Float
            if let d = direction {
                angle = atan2(d.y, d.x) + Float.random(in: -spread...spread)
            } else {
                angle = 2 * .pi * Float(i) / Float(count) + Float.random(in: -0.3...0.3)
            }
            let v = speed * Float.random(in: 0.6...1.2)
            var puff = puffs[nextPuff]
            nextPuff = (nextPuff + 1) % puffs.count
            puff.velocity = SIMD3(cos(angle) * v, Float.random(in: 0.5...1.2), sin(angle) * v)
            puff.age = 0
            puff.life = Float.random(in: 0.35...0.55)
            puff.size = Float.random(in: 0.32...0.48)
            puff.alive = true
            puff.node.simdPosition = feet + SIMD3(cos(angle), 0, sin(angle)) * 0.15
            puff.node.isHidden = false
            puffs[(nextPuff + puffs.count - 1) % puffs.count] = puff
        }
    }

    /// Puffs drift outward, slow down, rise a little, swell and then shrink away.
    private func updateDust(dt: Float) {
        for i in puffs.indices where puffs[i].alive {
            puffs[i].age += dt
            let t = puffs[i].age / puffs[i].life
            if t >= 1 {
                puffs[i].alive = false
                puffs[i].node.isHidden = true
                continue
            }
            let drag = max(0, 1 - 6 * dt)
            puffs[i].velocity.x *= drag
            puffs[i].velocity.z *= drag
            puffs[i].velocity.y *= max(0, 1 - 3 * dt)
            puffs[i].node.simdPosition += puffs[i].velocity * dt
            let scale = puffs[i].size * (0.6 + 0.8 * t) * (1 - t * t)
            puffs[i].node.simdScale = SIMD3(repeating: max(0.001, scale))
        }
    }

    /// Keeps the board's front and side edges out of the bottom of the frame.
    /// The lowest visible ray depends on the view's shape: a tall portrait view sees much
    /// further down (and so further forward) than a wide landscape one.
    private func clampedFocus(_ focus: SIMD3<Float>) -> SIMD3<Float> {
        let hHalf = Float(fieldOfViewDegrees) / 2 * .pi / 180          // projection is horizontal
        let vHalf = atan(tan(hHalf) / max(viewAspect, 0.1))
        let pitch = atan((cameraOffset.y - lookHeight) / cameraOffset.z)
        let bottom = pitch + vHalf                                     // angle below horizontal of the lowest ray

        // Where that ray meets the ground, measured forward (+z) from the focus point.
        let reach = cameraOffset.z - cameraOffset.y * cos(bottom) / sin(bottom)
        // Half the visible ground width along the bottom of the frame.
        let halfWide = cameraOffset.y / sin(bottom) * cos(vHalf) * tan(hHalf)

        let boardHalfX = stageHalf.x + 1
        let boardFrontZ = stageHalf.y + 1 + frontApron
        let margin: Float = 0.1
        let maxX = max(0, boardHalfX - margin - halfWide)
        var out = focus
        out.x = simd_clamp(out.x, -maxX, maxX)
        out.z = min(out.z, boardFrontZ - margin - reach)
        return out
    }


}
