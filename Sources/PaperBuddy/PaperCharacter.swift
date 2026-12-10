import CoreGraphics
import SceneKit
import simd

/// What a character wants to do this frame, from the player's controls or an NPC brain.
struct Intent {
    var move = SIMD2<Float>(0, 0)   // (x, z) on the floor; length 0…1 is the fraction of full speed
    var jump = false
    var face: Float? = nil          // +1 / -1: turn to face right / left without moving

    init(move: SIMD2<Float> = .zero, jump: Bool = false, face: Float? = nil) {
        self.move = move
        self.jump = jump
        self.face = face
    }

    init(_ input: InputState) {
        var dir = SIMD2<Float>((input.right ? 1 : 0) - (input.left ? 1 : 0),
                               (input.down ? 1 : 0) - (input.up ? 1 : 0))
        if simd_length(dir) > 0 { dir = simd_normalize(dir) }
        self.init(move: dir, jump: input.jump)
    }
}

/// One flat paper character in the 3D world: the player or an NPC.
///
/// Node hierarchy:
///   root (world position on the floor, scaled to the design's size)
///   └─ flipNode    (Y rotation: 0 = facing right, π = facing left → the paper "turn")
///      └─ wobbleNode (bob, lean, squash & stretch; pivot at the feet)
///         ├─ front card (sprite facing right)
///         └─ back card  (same sprite, UV-mirrored, rotated π — seen once the card has flipped)
final class PaperCharacter {
    let design: CharacterDesign
    let radius: Float   // collision footprint

    private let root = SCNNode()
    private let flipNode = SCNNode()
    private let wobbleNode = SCNNode()
    private let shadowNode = SCNNode()
    private let frontMaterial = SCNMaterial()
    private let backMaterial = SCNMaterial()

    private struct Frame: Hashable { var pose: Pose; var facing: Facing }
    private var sprites: [Frame: CGImage] = [:]
    private var currentFrame: Frame?

    // Side ↔ back turn: the card squashes to a sliver, swaps sprite at the midpoint, then opens up.
    private var shownFacing: Facing = .side
    private var wantedFacing: Facing = .side
    private var turnProgress: Float = 1   // 0…1 while turning, 1 when idle
    private let turnDuration: Float = 0.14

    // Simulation state
    private(set) var position: SIMD2<Float>             // on the floor plane: (x, z)
    var velocity = SIMD2<Float>(0, 0)
    private(set) var height: Float = 0
    private(set) var groundHeight: Float = 0            // floor (0) or the top of the bush underfoot
    private var verticalSpeed: Float = 0
    private(set) var facingRight = true
    private var flipAngle: Float = 0
    private var spinSign: Float = 1
    private var curl: Float = 0
    private var curlVelocity: Float = 0
    private var walkPhase: Float = 0
    private var walkAmount: Float = 0
    private var landSquash: Float = 0
    private var time: Float
    private var wasMoving = false
    private(set) var justJumped = false

    // Tuning
    private let cardSize = CGSize(width: 1.2, height: 1.8)
    let moveSpeed: Float = 3.2
    private let acceleration: Float = 22               // reaches full speed in ~0.15 s
    private let deceleration: Float = 14               // slides ~0.35 units to a stop
    private let flipDuration: Float = 0.16
    private let curlStrength: Float = 0.28             // how far (scene units) the edges bend at the peak

    var isGrounded: Bool { height <= groundHeight + 0.001 }

    init(design: CharacterDesign, at position: SIMD2<Float>, facingRight: Bool = true, in scene: SCNScene) {
        self.design = design
        self.radius = 0.3 * design.scale
        self.position = position
        self.facingRight = facingRight
        self.flipAngle = facingRight ? 0 : .pi
        self.time = Float.random(in: 0...10)   // so idle breathing isn't in lockstep across characters

        for pose in Pose.allCases {
            for facing in Facing.allCases {
                sprites[Frame(pose: pose, facing: facing)] = SpriteFactory.character(pose, facing: facing, design: design)
            }
        }
        buildNodes(in: scene)
    }

    // MARK: Nodes

    /// Bends the card in its local space. Two terms:
    ///  - `curlS`  (odd, u·|u|): the edges trail behind the spin like paper pushing through air.
    ///  - `curlCup` (even, u²): the whole sheet cups slightly.
    /// The bend grows toward the top of the card (the feet stay planted), and normals are
    /// tilted to match so the lighting shades the curve.
    private static let curlShader = """
    #pragma arguments
    float curlS;
    float curlCup;
    float halfWidth;
    float halfHeight;
    #pragma body
    float u = _geometry.position.x / halfWidth;
    float v = clamp((_geometry.position.y / halfHeight + 1.0) * 0.5, 0.0, 1.0);
    float k = 0.45 + 0.55 * v;
    _geometry.position.z += k * (curlS * u * abs(u) + curlCup * u * u);
    float dzdx = k * (curlS * 2.0 * abs(u) + curlCup * 2.0 * u) / halfWidth;
    _geometry.normal = normalize(float3(-dzdx, 0.0, 1.0));
    """

    private func buildNodes(in scene: SCNScene) {
        for m in [frontMaterial, backMaterial] {
            PaperWorld.configure(m, nil)
            m.shaderModifiers?[.geometry] = Self.curlShader
            m.setValue(Float(cardSize.width / 2), forKey: "halfWidth")
            m.setValue(Float(cardSize.height / 2), forKey: "halfHeight")
            m.setValue(Float(0), forKey: "curlS")
            m.setValue(Float(0), forKey: "curlCup")
        }
        // The back card shows the same image mirrored (u → 1 − u), so after the flip the
        // character faces left. Mirroring in UV space halves the number of sprite images.
        backMaterial.diffuse.contentsTransform = SCNMatrix4(simd_float4x4(
            SIMD4(-1, 0, 0, 0), SIMD4(0, 1, 0, 0), SIMD4(0, 0, 1, 0), SIMD4(1, 0, 0, 1)))

        // Subdivided horizontally so the vertex shader has something to bend.
        func card(_ material: SCNMaterial, z: CGFloat) -> SCNNode {
            let plane = SCNPlane(width: cardSize.width, height: cardSize.height)
            plane.widthSegmentCount = 24
            plane.heightSegmentCount = 4
            plane.materials = [material]
            let node = SCNNode(geometry: plane)
            node.position = SCNVector3(0, cardSize.height / 2, z)
            return node
        }
        let back = card(backMaterial, z: -0.002)
        back.eulerAngles.y = .pi
        wobbleNode.addChildNode(card(frontMaterial, z: 0.002))
        wobbleNode.addChildNode(back)
        flipNode.addChildNode(wobbleNode)
        root.addChildNode(flipNode)
        root.simdScale = SIMD3(repeating: design.scale)
        scene.rootNode.addChildNode(root)

        let shadowPlane = SCNPlane(width: 1.1 * CGFloat(design.scale), height: 0.55 * CGFloat(design.scale))
        let sm = SCNMaterial()
        sm.diffuse.contents = PaperWorld.shadowImage
        sm.lightingModel = .constant
        sm.writesToDepthBuffer = false
        shadowPlane.materials = [sm]
        shadowNode.geometry = shadowPlane
        shadowNode.eulerAngles.x = -.pi / 2
        scene.rootNode.addChildNode(shadowNode)
    }

    // MARK: Simulation

    func update(dt: Float, intent: Intent, world: PaperWorld) {
        time += dt
        justJumped = false
        let move = simd_length(intent.move) > 1 ? simd_normalize(intent.move) : intent.move
        let moving = simd_length(move) > 0.05
        let grounded = isGrounded

        // A puff behind the feet when setting off from standing.
        if moving && !wasMoving && grounded && simd_length(velocity) < 0.5 && dt > 0 {
            world.spawnDust(at: feet, count: 3, toward: -move, spread: 0.6, speed: 1.2)
        }
        wasMoving = moving

        // Ease up to speed, slide to a stop.
        velocity = Self.approach(velocity, move * moveSpeed, maxStep: (moving ? acceleration : deceleration) * dt)
        position += velocity * dt
        world.resolveCollisions(for: self)

        // The paper turn: horizontal movement (or an explicit `face`) sets facing; the card
        // spins about Y. Reversing at speed on the ground kicks dust the way you were going.
        let wasFacingRight = facingRight
        if let face = intent.face { facingRight = face > 0 }
        else if move.x > 0.25 { facingRight = true }
        else if move.x < -0.25 { facingRight = false }
        if facingRight != wasFacingRight && grounded && simd_length(velocity) > 1 && dt > 0 {
            world.spawnDust(at: feet, count: 4, toward: SIMD2(wasFacingRight ? 1 : -1, 0), spread: 0.9, speed: 1.6)
        }
        let target: Float = facingRight ? 0 : .pi
        if target != flipAngle { spinSign = target > flipAngle ? 1 : -1 }
        let step = (.pi / flipDuration) * dt
        flipAngle = flipAngle < target ? min(target, flipAngle + step) : max(target, flipAngle - step)
        let flipProgress = sin(flipAngle) // 0 when flat-on, 1 when edge-on
        updateCurl(dt: dt, flipProgress: flipProgress)

        // Walking away from the camera shows the back sprite; walking toward it (or turning to
        // face someone) shows the side again. Pure left/right movement keeps whichever is showing.
        if intent.face != nil || move.y > 0.3 { wantedFacing = .side } else if move.y < -0.3 { wantedFacing = .away }
        if turnProgress >= 1 && wantedFacing != shownFacing { turnProgress = 0 }
        if turnProgress < 1 {
            turnProgress = min(1, turnProgress + dt / turnDuration)
            if turnProgress >= 0.5 { shownFacing = wantedFacing }
        }
        let turnSquash = max(0.06, abs(cos(turnProgress * .pi))) // 1 → sliver → 1

        // Jump with gravity, squash on landing. The ground is the floor, or the top of a low
        // obstacle you're over: come down on a bush and you stand on it; walk off and you drop.
        if intent.jump && grounded { verticalSpeed = 7; justJumped = true }
        groundHeight = world.groundLevel(at: position, radius: radius)
        verticalSpeed -= 24 * dt
        height += verticalSpeed * dt
        if height <= groundHeight {
            if verticalSpeed < -4 {
                landSquash = 1
                world.spawnDust(at: feet, count: 7, toward: nil, spread: 0, speed: 1.5)   // ring around the feet
            }
            height = groundHeight
            verticalSpeed = 0
        }
        world.resolveCollisions(for: self)   // dropping below a bush's top while beside it nudges you off its edge
        landSquash = max(0, landSquash - dt * 5)
        let airborne = !isGrounded

        // Walk cycle, driven by actual speed so the stride slows as you ease in and slide out.
        let speedRatio = min(1, simd_length(velocity) / moveSpeed)
        walkAmount += ((airborne ? 0 : speedRatio) - walkAmount) * min(1, dt * 12)
        if !airborne { walkPhase += dt * 13 * max(speedRatio, walkAmount * 0.5) }
        let bob = abs(sin(walkPhase)) * 0.13 * walkAmount
        let rock = sin(walkPhase) * 0.05 * walkAmount
        let lean = -0.07 * walkAmount
        let breathe = sin(time * 2.6) * 0.022 * (1 - walkAmount)
        let stretch = airborne ? min(0.14, abs(verticalSpeed) * 0.02) : 0
        let squash = sin(landSquash * .pi * 0.5) * 0.28

        let scaleY = 1 + breathe + stretch - squash + flipProgress * 0.06
        let scaleX = (1 - breathe * 0.5 - stretch * 0.5 + squash * 0.8) * turnSquash

        // walkPhase advances 2π per full stride; the sprite cycle uses the same angle, so the
        // passing poses (one foot lifted) land on the peaks of the bob.
        let pose: Pose
        if airborne {
            pose = .walk(Pose.walkFrames * 3 / 4)   // near foot tucked up
        } else if walkAmount > 0.25 {
            let cycle = walkPhase.truncatingRemainder(dividingBy: 2 * .pi) / (2 * .pi)
            pose = .walk(Int((cycle * Float(Pose.walkFrames)).rounded()) % Pose.walkFrames)
        } else {
            pose = .idle
        }
        setFrame(Frame(pose: pose, facing: shownFacing))

        // Apply to nodes (the root is scaled, so in-card offsets are in unscaled units).
        root.simdPosition = SIMD3(position.x, 0, position.y)
        flipNode.simdEulerAngles = SIMD3(0, flipAngle, 0)
        wobbleNode.simdPosition = SIMD3(0, (height + bob) / design.scale, 0)
        wobbleNode.simdEulerAngles = SIMD3(0, 0, rock + lean)
        wobbleNode.simdScale = SIMD3(scaleX, scaleY, 1)

        let lift = height - groundHeight + bob
        let s = max(0.45, 1 - lift * 0.35)
        shadowNode.simdPosition = SIMD3(position.x, groundHeight + 0.01, position.y + 0.02)
        shadowNode.simdScale = SIMD3(s, s, 1)
        shadowNode.opacity = CGFloat(s)
    }

    /// Where dust comes from: at the feet, a touch in front of the card.
    private var feet: SIMD3<Float> { SIMD3(position.x, height + 0.12, position.y + 0.05) }

    /// Called by the world's collision pass.
    func setPosition(_ p: SIMD2<Float>) { position = p }

    // MARK: Helpers

    /// Moves `value` toward `target` by at most `maxStep`.
    private static func approach(_ value: SIMD2<Float>, _ target: SIMD2<Float>, maxStep: Float) -> SIMD2<Float> {
        let delta = target - value
        let distance = simd_length(delta)
        return distance <= maxStep ? target : value + delta / distance * maxStep
    }

    /// Paper curl during the flip. A positive spin moves the card's +x edge toward -z, so a
    /// positive `curlS` pushes that edge back: the edges trail the rotation. The curl follows
    /// its target through an underdamped spring, so the sheet flutters flat after the turn.
    private func updateCurl(dt: Float, flipProgress: Float) {
        let target = spinSign * flipProgress * curlStrength
        if dt > 0 {
            curlVelocity += ((target - curl) * 420 - curlVelocity * 22) * dt
            curl += curlVelocity * dt
        }
        let cup = abs(curl) * 0.35
        frontMaterial.setValue(curl, forKey: "curlS")
        backMaterial.setValue(curl, forKey: "curlS")
        // The back card is rotated π about Y, which flips the sign of an even bend but not an odd one.
        frontMaterial.setValue(cup, forKey: "curlCup")
        backMaterial.setValue(-cup, forKey: "curlCup")
    }

    private func setFrame(_ frame: Frame) {
        guard frame != currentFrame, let image = sprites[frame] else { return }
        currentFrame = frame
        frontMaterial.diffuse.contents = image
        backMaterial.diffuse.contents = image
    }
}
