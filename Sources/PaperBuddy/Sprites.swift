import CoreGraphics
import Foundation

/// Poses for the paper character: standing still, or one frame of the walk cycle.
enum Pose: Hashable {
    case idle
    case walk(Int)   // 0..<walkFrames, one full stride (two steps)

    static let walkFrames = 8
    static var allCases: [Pose] { [.idle] + (0..<walkFrames).map { .walk($0) } }
}

/// Which side of the character the sprite shows: profile (facing right) or its back (walking away).
enum Facing: CaseIterable { case side, away }

/// Everything that makes one paper character look different from another.
struct CharacterDesign {
    enum Accessory { case sprout, ears, acornCap, antenna, beanie }
    enum Eyes { case tall, round, sleepy, dots }

    var name: String
    var skin: CGColor
    var tunic: CGColor
    var boots: CGColor
    var scarf: CGColor?          // nil: no scarf
    var pack: CGColor?           // nil: no backpack
    var accessory: Accessory
    var accessoryColor: CGColor  // cap, antenna bulb, beanie…
    var eyes: Eyes
    var scale: Float = 1         // size in the world

    private static func rgb(_ r: CGFloat, _ g: CGFloat, _ b: CGFloat) -> CGColor {
        CGColor(red: r, green: g, blue: b, alpha: 1)
    }

    static let hero = CharacterDesign(
        name: "Sprout", skin: rgb(1.0, 0.86, 0.72), tunic: rgb(0.16, 0.55, 0.62), boots: rgb(0.45, 0.28, 0.18),
        scarf: rgb(0.88, 0.27, 0.25), pack: rgb(0.95, 0.70, 0.24),
        accessory: .sprout, accessoryColor: rgb(0.38, 0.72, 0.30), eyes: .tall)

    static let cast: [CharacterDesign] = [
        CharacterDesign(
            name: "Fig", skin: rgb(0.80, 0.73, 0.95), tunic: rgb(0.48, 0.30, 0.62), boots: rgb(0.30, 0.22, 0.32),
            scarf: nil, pack: nil,
            accessory: .ears, accessoryColor: rgb(1.0, 0.68, 0.78), eyes: .round, scale: 0.9),
        CharacterDesign(
            name: "Nutmeg", skin: rgb(0.98, 0.82, 0.60), tunic: rgb(0.46, 0.56, 0.26), boots: rgb(0.40, 0.26, 0.16),
            scarf: rgb(0.95, 0.56, 0.20), pack: nil,
            accessory: .acornCap, accessoryColor: rgb(0.56, 0.36, 0.20), eyes: .sleepy, scale: 0.78),
        CharacterDesign(
            name: "Volt", skin: rgb(0.82, 0.88, 0.93), tunic: rgb(0.35, 0.42, 0.56), boots: rgb(0.22, 0.24, 0.30),
            scarf: rgb(0.98, 0.82, 0.26), pack: rgb(0.92, 0.48, 0.30),
            accessory: .antenna, accessoryColor: rgb(0.98, 0.82, 0.26), eyes: .dots, scale: 1.05),
        CharacterDesign(
            name: "Bea", skin: rgb(0.87, 0.66, 0.50), tunic: rgb(0.94, 0.45, 0.45), boots: rgb(0.20, 0.26, 0.45),
            scarf: rgb(0.20, 0.60, 0.60), pack: rgb(0.72, 0.62, 0.92),
            accessory: .beanie, accessoryColor: rgb(0.30, 0.52, 0.82), eyes: .tall, scale: 0.95),
    ]
}

/// Draws "paper cut-out" sprites procedurally with Core Graphics:
/// every shape gets a thick white paper margin first, then is filled and inked on top,
/// so the whole sprite reads like a single piece of cardstock cut with scissors.
enum SpriteFactory {
    static let characterSize = CGSize(width: 256, height: 384)

    // MARK: Palette
    private static let paper = CGColor(red: 0.99, green: 0.98, blue: 0.94, alpha: 1)
    private static let paperShade = CGColor(red: 0.0, green: 0.0, blue: 0.0, alpha: 0.18)
    private static let ink = CGColor(red: 0.13, green: 0.11, blue: 0.14, alpha: 1)
    private static let leaf = CGColor(red: 0.38, green: 0.72, blue: 0.30, alpha: 1)
    private static let leafDark = CGColor(red: 0.24, green: 0.55, blue: 0.27, alpha: 1)
    private static let cheek = CGColor(red: 1.0, green: 0.58, blue: 0.58, alpha: 0.9)
    private static let white = CGColor(red: 1, green: 1, blue: 1, alpha: 1)
    private static let bark = CGColor(red: 0.55, green: 0.36, blue: 0.22, alpha: 1)

    private struct Part {
        var path: CGPath
        var color: CGColor
        var outline = true
    }

    private static func ellipse(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat) -> CGPath {
        CGPath(ellipseIn: CGRect(x: x, y: y, width: w, height: h), transform: nil)
    }

    private static func rounded(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat, _ r: CGFloat) -> CGPath {
        CGPath(roundedRect: CGRect(x: x, y: y, width: w, height: h), cornerWidth: r, cornerHeight: r, transform: nil)
    }

    // MARK: Public sprites

    /// The character facing right. `mirrored` produces the image for the back of the card,
    /// so when the card is flipped 180° the character faces left.
    static func character(_ pose: Pose, facing: Facing = .side, design: CharacterDesign = .hero,
                          mirrored: Bool = false) -> CGImage {
        render(size: characterSize, mirrored: mirrored) { ctx in
            drawPaper(ctx, parts: facing == .side ? characterParts(pose, design) : characterBackParts(pose, design))
        }
    }

    static func tree(mirrored: Bool = false) -> CGImage {
        render(size: CGSize(width: 256, height: 384), mirrored: mirrored) { ctx in
            drawPaper(ctx, parts: [
                Part(path: rounded(108, 18, 40, 140, 12), color: bark),
                Part(path: ellipse(30, 120, 196, 150), color: leafDark),
                Part(path: ellipse(56, 200, 150, 130), color: leaf),
                Part(path: ellipse(92, 280, 90, 80), color: leaf),
                Part(path: ellipse(84, 230, 30, 18), color: white, outline: false),
            ])
        }
    }

    static func bush() -> CGImage {
        render(size: CGSize(width: 256, height: 160), mirrored: false) { ctx in
            drawPaper(ctx, parts: [
                Part(path: ellipse(20, 18, 110, 96), color: leafDark),
                Part(path: ellipse(126, 18, 110, 96), color: leafDark),
                Part(path: ellipse(70, 30, 120, 110), color: leaf),
                Part(path: ellipse(98, 96, 22, 14), color: white, outline: false),
            ])
        }
    }

    /// A little cut-paper dust cloud.
    static func dustPuff() -> CGImage {
        let cream = CGColor(red: 0.97, green: 0.94, blue: 0.87, alpha: 1)
        return render(size: CGSize(width: 96, height: 96), mirrored: false) { ctx in
            drawPaper(ctx, parts: [
                Part(path: ellipse(12, 26, 40, 36), color: cream),
                Part(path: ellipse(42, 22, 42, 40), color: cream),
                Part(path: ellipse(28, 44, 40, 38), color: cream),
            ], margin: 6, inkWidth: 4)
        }
    }

    /// Soft blob shadow drawn under the paper character.
    static func shadow() -> CGImage {
        let size = CGSize(width: 128, height: 128)
        return render(size: size, mirrored: false) { ctx in
            let colors = [CGColor(red: 0, green: 0, blue: 0, alpha: 0.45), CGColor(red: 0, green: 0, blue: 0, alpha: 0)] as CFArray
            let gradient = CGGradient(colorsSpace: CGColorSpace(name: CGColorSpace.sRGB), colors: colors, locations: [0.35, 1])!
            ctx.drawRadialGradient(gradient, startCenter: CGPoint(x: 64, y: 64), startRadius: 0,
                                   endCenter: CGPoint(x: 64, y: 64), endRadius: 64, options: [])
        }
    }

    /// Two-tone checker used as the floor so movement is easy to read.
    static func floorTile() -> CGImage {
        render(size: CGSize(width: 256, height: 256), mirrored: false) { ctx in
            ctx.setFillColor(CGColor(red: 0.55, green: 0.80, blue: 0.42, alpha: 1))
            ctx.fill(CGRect(x: 0, y: 0, width: 256, height: 256))
            ctx.setFillColor(CGColor(red: 0.50, green: 0.75, blue: 0.38, alpha: 1))
            ctx.fill(CGRect(x: 0, y: 0, width: 128, height: 128))
            ctx.fill(CGRect(x: 128, y: 128, width: 128, height: 128))
        }
    }

    // MARK: Character layout (canvas 256×384, origin bottom-left, facing right)

    /// Where everything is at one moment of the stride. `p` runs 0…2π over one full cycle
    /// (two steps). The near foot is planted furthest forward at p = 0, slides back under the
    /// body while planted (0…π), then lifts and swings forward (π…2π). The far foot is half a
    /// cycle behind. p = π/2 and 3π/2 are the "passing" poses, where the walk bob peaks.
    private struct Stride {
        let p: CGFloat
        let moving: Bool

        init(_ pose: Pose) {
            switch pose {
            case .idle: p = 0; moving = false
            case .walk(let i): p = 2 * .pi * CGFloat(i) / CGFloat(Pose.walkFrames); moving = true
            }
        }

        /// Forward offset (-1…1) and lift (0…1) of a foot `offset` radians into the cycle.
        func foot(_ offset: CGFloat) -> (forward: CGFloat, lift: CGFloat) {
            (cos(p + offset), max(0, -sin(p + offset)))
        }

        /// Sway for things that trail the motion (scarf, sprout): twice per cycle, once per step.
        func flutter(lag: CGFloat = 0) -> CGFloat { moving ? sin(2 * p - lag) : 0 }
    }

    private static func rotated(_ path: CGPath, _ angle: CGFloat, around c: CGPoint) -> CGPath {
        var t = CGAffineTransform(translationX: c.x, y: c.y).rotated(by: angle).translatedBy(x: -c.x, y: -c.y)
        return path.copy(using: &t) ?? path
    }

    private static func darker(_ c: CGColor, _ f: CGFloat = 0.82) -> CGColor {
        guard let comps = c.converted(to: CGColorSpace(name: CGColorSpace.sRGB)!, intent: .defaultIntent, options: nil)?.components,
              comps.count >= 3 else { return c }
        return CGColor(red: comps[0] * f, green: comps[1] * f, blue: comps[2] * f, alpha: 1)
    }

    /// Head accessory, split into what sits behind the head (ears) and what sits on top.
    /// Springy bits sway with the stride, a beat behind the body.
    private static func accessory(_ d: CharacterDesign, _ s: Stride) -> (behind: [Part], front: [Part]) {
        let sway = -0.10 * s.flutter(lag: 0.8)
        let c = d.accessoryColor
        switch d.accessory {
        case .sprout:
            let base = CGPoint(x: 128, y: 296)
            return ([], [
                Part(path: rotated(rounded(122, 292, 12, 44, 6), sway, around: base), color: darker(c, 0.65)),
                Part(path: rotated(ellipse(132, 318, 50, 26), sway * 1.4, around: base), color: c),
                Part(path: rotated(ellipse(80, 312, 46, 24), sway * 1.4, around: base), color: c),
            ])
        case .ears:
            let flick = 0.06 * s.flutter(lag: 0.4)
            let left = CGPoint(x: 92, y: 278), right = CGPoint(x: 162, y: 282)
            return ([
                Part(path: rotated(ellipse(68, 262, 46, 74), 0.35 + flick, around: left), color: d.skin),
                Part(path: rotated(ellipse(80, 280, 22, 40), 0.35 + flick, around: left), color: c, outline: false),
                Part(path: rotated(ellipse(138, 266, 46, 74), -0.25 - flick, around: right), color: d.skin),
                Part(path: rotated(ellipse(150, 284, 22, 40), -0.25 - flick, around: right), color: c, outline: false),
            ], [])
        case .acornCap:
            let base = CGPoint(x: 128, y: 330)
            return ([], [
                Part(path: ellipse(36, 250, 184, 86), color: c),
                Part(path: rounded(40, 262, 176, 18, 9), color: darker(c), outline: false),
                Part(path: rotated(rounded(121, 326, 14, 28, 7), sway, around: base), color: darker(c, 0.7)),
            ])
        case .antenna:
            let base = CGPoint(x: 128, y: 294)
            return ([], [
                Part(path: rotated(rounded(124, 290, 8, 50, 4), sway * 1.6, around: base), color: rgb(0.45, 0.48, 0.55)),
                Part(path: rotated(ellipse(113, 330, 30, 30), sway * 1.6, around: base), color: c),
                Part(path: rotated(ellipse(120, 344, 9, 9), sway * 1.6, around: base), color: white, outline: false),
            ])
        case .beanie:
            let base = CGPoint(x: 128, y: 330)
            return ([], [
                Part(path: ellipse(46, 244, 164, 116), color: c),
                Part(path: rounded(40, 244, 176, 30, 15), color: darker(c)),
                Part(path: rotated(ellipse(110, 334, 36, 32), sway, around: base), color: rgb(0.97, 0.94, 0.87)),
            ])
        }
    }

    private static func rgb(_ r: CGFloat, _ g: CGFloat, _ b: CGFloat) -> CGColor {
        CGColor(red: r, green: g, blue: b, alpha: 1)
    }

    /// Face for the side view (facing right).
    private static func face(_ d: CharacterDesign) -> [Part] {
        var parts: [Part]
        switch d.eyes {
        case .tall:
            parts = [
                Part(path: ellipse(136, 206, 18, 36), color: ink, outline: false),
                Part(path: ellipse(172, 206, 18, 36), color: ink, outline: false),
                Part(path: ellipse(141, 228, 7, 10), color: white, outline: false),
                Part(path: ellipse(177, 228, 7, 10), color: white, outline: false),
            ]
        case .round:
            parts = [
                Part(path: ellipse(134, 212, 24, 26), color: ink, outline: false),
                Part(path: ellipse(170, 212, 24, 26), color: ink, outline: false),
                Part(path: ellipse(142, 226, 8, 8), color: white, outline: false),
                Part(path: ellipse(178, 226, 8, 8), color: white, outline: false),
            ]
        case .sleepy:
            parts = [
                Part(path: rounded(132, 220, 26, 8, 4), color: ink, outline: false),
                Part(path: rounded(168, 220, 26, 8, 4), color: ink, outline: false),
            ]
        case .dots:
            parts = [
                Part(path: ellipse(142, 218, 13, 15), color: ink, outline: false),
                Part(path: ellipse(176, 218, 13, 15), color: ink, outline: false),
            ]
        }
        parts.append(Part(path: ellipse(186, 184, 22, 13), color: cheek, outline: false))
        return parts
    }

    private static func characterParts(_ pose: Pose, _ d: CharacterDesign) -> [Part] {
        let s = Stride(pose)

        // Feet: idle stands with feet apart; walking moves them along the stride.
        let near, far: CGPoint
        if s.moving {
            let a = s.foot(0), b = s.foot(.pi)
            near = CGPoint(x: 106 + 32 * a.forward, y: 22 + 14 * a.lift)
            far = CGPoint(x: 106 + 32 * b.forward, y: 22 + 14 * b.lift)
        } else {
            near = CGPoint(x: 132, y: 22)
            far = CGPoint(x: 80, y: 22)
        }
        // The near hand swings opposite the near foot, rising a little as it comes forward.
        let swing = s.moving ? -cos(s.p) : 0
        let hand = CGPoint(x: 140 + 14 * swing, y: 72 + 6 * max(0, swing))
        // Scarf tail streams back from the neck and flaps with each step.
        let tailAngle = s.moving ? 0.12 + 0.14 * s.flutter() : 0
        let tail = rotated(rounded(34, 128, 48, 22, 11), tailAngle, around: CGPoint(x: 82, y: 139))
        let acc = accessory(d, s)

        var parts: [Part] = []
        if let pack = d.pack { parts.append(Part(path: rounded(48, 70, 42, 74, 14), color: pack)) }
        parts += [
            Part(path: ellipse(far.x, far.y, 46, 26), color: d.boots),          // far boot
            Part(path: rounded(80, 40, 96, 110, 38), color: d.tunic),           // body
            Part(path: ellipse(near.x, near.y, 46, 26), color: d.boots),        // near boot
            Part(path: ellipse(hand.x, hand.y, 30, 44), color: d.skin),         // hand
        ]
        if let scarf = d.scarf { parts.append(Part(path: tail, color: scarf)) }
        parts += acc.behind
        parts.append(Part(path: ellipse(44, 140, 168, 160), color: d.skin))  // head
        if let scarf = d.scarf { parts.append(Part(path: rounded(66, 136, 124, 28, 14), color: scarf)) }
        return parts + acc.front + face(d)
    }

    /// Seen from behind: no face, backpack centred on the back, scarf tail hanging down.
    /// Feet lift alternately (and look smaller as they swing away); hands swing opposite.
    private static func characterBackParts(_ pose: Pose, _ d: CharacterDesign) -> [Part] {
        let s = Stride(pose)
        let left = s.moving ? s.foot(0).lift : 0
        let right = s.moving ? s.foot(.pi).lift : 0
        let handSwing = s.moving ? sin(s.p) : 0
        let tail = rotated(rounded(106, 98, 26, 56, 12), 0.12 * s.flutter(), around: CGPoint(x: 119, y: 150))
        let acc = accessory(d, s)

        // Seen from behind, a stepping boot shows its heel rising toward us, so boots sit in
        // front of the body; it also narrows as the toe points away.
        func boot(_ x: CGFloat, _ lift: CGFloat) -> Part {
            Part(path: ellipse(x + 4 * lift, 20 + 16 * lift, 46 - 8 * lift, 26 - 2 * lift), color: d.boots)
        }

        var parts: [Part] = [
            Part(path: ellipse(56 - 3 * handSwing, 72 + 13 * handSwing, 30, 44), color: d.skin),   // left hand
            Part(path: ellipse(170 - 3 * handSwing, 72 - 13 * handSwing, 30, 44), color: d.skin),  // right hand
            Part(path: rounded(80, 40, 96, 110, 38), color: d.tunic),           // body
            boot(78, left),
            boot(132, right),
        ]
        if let pack = d.pack {
            parts += [
                Part(path: rounded(90, 58, 76, 80, 16), color: pack),           // backpack
                Part(path: rounded(90, 108, 76, 30, 12), color: darker(pack)),  // backpack flap
                Part(path: ellipse(120, 112, 16, 12), color: d.boots),          // buckle
            ]
        }
        if let scarf = d.scarf { parts.append(Part(path: tail, color: scarf)) }
        parts += acc.behind
        parts.append(Part(path: ellipse(44, 140, 168, 160), color: d.skin))  // back of head
        if let scarf = d.scarf { parts.append(Part(path: rounded(66, 136, 124, 28, 14), color: scarf)) }
        return parts + acc.front
    }

    // MARK: Rendering helpers

    private static func drawPaper(_ ctx: CGContext, parts: [Part], margin: CGFloat = 13, inkWidth: CGFloat = 5) {
        ctx.setLineJoin(.round)
        ctx.setLineCap(.round)

        // 1. Faint cardstock edge shadow, offset down-right.
        ctx.saveGState()
        ctx.translateBy(x: 3, y: -4)
        for p in parts {
            ctx.addPath(p.path)
            ctx.setFillColor(paperShade)
            ctx.setStrokeColor(paperShade)
            ctx.setLineWidth(margin * 2)
            ctx.drawPath(using: .fillStroke)
        }
        ctx.restoreGState()

        // 2. White paper silhouette (the scissor-cut margin).
        for p in parts {
            ctx.addPath(p.path)
            ctx.setFillColor(paper)
            ctx.setStrokeColor(paper)
            ctx.setLineWidth(margin * 2)
            ctx.drawPath(using: .fillStroke)
        }

        // 3. Coloured, inked shapes.
        for p in parts {
            ctx.addPath(p.path)
            ctx.setFillColor(p.color)
            if p.outline {
                ctx.setStrokeColor(ink)
                ctx.setLineWidth(inkWidth)
                ctx.drawPath(using: .fillStroke)
            } else {
                ctx.drawPath(using: .fill)
            }
        }
    }

    private static func render(size: CGSize, mirrored: Bool, _ draw: (CGContext) -> Void) -> CGImage {
        let ctx = CGContext(
            data: nil, width: Int(size.width), height: Int(size.height),
            bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpace(name: CGColorSpace.sRGB)!,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        )!
        if mirrored {
            ctx.translateBy(x: size.width, y: 0)
            ctx.scaleBy(x: -1, y: 1)
        }
        draw(ctx)
        return ctx.makeImage()!
    }
}
