#if os(macOS)
import AppKit
import SceneKit
import SwiftUI

@main
struct PaperBuddyApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate

    var body: some Scene {
        WindowGroup("Paper Buddy") {
            ContentView()
                .frame(minWidth: 900, minHeight: 560)
        }
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationWillFinishLaunching(_ notification: Notification) {
        // `swift run PaperBuddy --snapshot <dir>` renders a few frames to PNG and quits.
        let args = CommandLine.arguments
        if let i = args.firstIndex(of: "--snapshot") {
            let dir = i + 1 < args.count ? args[i + 1] : FileManager.default.currentDirectoryPath
            Snapshotter.run(outputDirectory: URL(fileURLWithPath: dir))
            exit(0)
        }
        // Launched from `swift run` there's no app bundle, so make sure we get a Dock icon and key focus.
        NSApp.setActivationPolicy(.regular)
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.activate(ignoringOtherApps: true)
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }
}

/// Offscreen renderer used to check the look without opening a window.
enum Snapshotter {
    /// Every pose side by side: top row side view, bottom row back view.
    static func writeSpriteSheet(to url: URL) {
        let poses = Pose.allCases
        let cell = SpriteFactory.characterSize
        let ctx = CGContext(data: nil, width: Int(cell.width) * poses.count, height: Int(cell.height) * 2,
                            bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        ctx.setFillColor(CGColor(red: 0.62, green: 0.83, blue: 0.96, alpha: 1))
        ctx.fill(CGRect(x: 0, y: 0, width: ctx.width, height: ctx.height))
        for (i, pose) in poses.enumerated() {
            for (row, facing) in [Facing.away, .side].enumerated() {
                let image = SpriteFactory.character(pose, facing: facing, mirrored: false)
                ctx.draw(image, in: CGRect(x: CGFloat(i) * cell.width, y: CGFloat(row) * cell.height,
                                           width: cell.width, height: cell.height))
            }
        }
        let rep = NSBitmapImageRep(cgImage: ctx.makeImage()!)
        try? rep.representation(using: .png, properties: [:])?.write(to: url)
    }

    /// One row per character design: idle, two walk frames, then the same from behind.
    static func writeCastSheet(to url: URL) {
        let designs = [CharacterDesign.hero] + CharacterDesign.cast
        let columns: [(Pose, Facing)] = [(.idle, .side), (.walk(2), .side), (.walk(6), .side),
                                         (.idle, .away), (.walk(2), .away)]
        let cell = SpriteFactory.characterSize
        let ctx = CGContext(data: nil, width: Int(cell.width) * columns.count, height: Int(cell.height) * designs.count,
                            bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        ctx.setFillColor(CGColor(red: 0.62, green: 0.83, blue: 0.96, alpha: 1))
        ctx.fill(CGRect(x: 0, y: 0, width: ctx.width, height: ctx.height))
        for (row, design) in designs.reversed().enumerated() {
            for (i, (pose, facing)) in columns.enumerated() {
                let image = SpriteFactory.character(pose, facing: facing, design: design)
                ctx.draw(image, in: CGRect(x: CGFloat(i) * cell.width, y: CGFloat(row) * cell.height,
                                           width: cell.width, height: cell.height))
            }
        }
        let rep = NSBitmapImageRep(cgImage: ctx.makeImage()!)
        try? rep.representation(using: .png, properties: [:])?.write(to: url)
    }

    static func run(outputDirectory: URL) {
        try? FileManager.default.createDirectory(at: outputDirectory, withIntermediateDirectories: true)
        writeSpriteSheet(to: outputDirectory.appendingPathComponent("0-sprite-sheet.png"))
        writeCastSheet(to: outputDirectory.appendingPathComponent("0-cast-sheet.png"))
        var world = PaperWorld()
        let renderer = SCNRenderer(device: MTLCreateSystemDefaultDevice(), options: nil)
        renderer.scene = world.scene
        renderer.pointOfView = world.cameraNode

        let dt: Float = 1.0 / 60.0
        func simulate(_ frames: Int, _ input: InputState) {
            for _ in 0..<frames { world.update(dt: dt, input: input) }
        }
        var size = CGSize(width: 960, height: 560)
        world.viewAspect = Float(size.width / size.height)
        func shot(_ name: String) {
            let image = renderer.snapshot(atTime: 0, with: size, antialiasingMode: .multisampling4X)
            guard let tiff = image.tiffRepresentation, let rep = NSBitmapImageRep(data: tiff),
                  let png = rep.representation(using: .png, properties: [:]) else { return }
            try? png.write(to: outputDirectory.appendingPathComponent("\(name).png"))
        }

        simulate(60, InputState())
        shot("1-idle")
        simulate(40, InputState(right: true))
        shot("2-walk-right")
        for i in 1...6 {   // the flip + curl, sampled every 2 frames
            simulate(2, InputState(left: true))
            shot("3-flip-\(i)")
        }
        simulate(30, InputState(left: true))
        shot("4-walk-left")
        simulate(1, InputState(jump: true))
        simulate(12, InputState())
        shot("5-jump")
        simulate(60, InputState())
        simulate(4, InputState(up: true))
        shot("6-turning-away")
        simulate(30, InputState(up: true))
        shot("7-walk-away")
        simulate(30, InputState(left: true, up: true))
        shot("8-walk-away-left")

        // Board edges: walk into the front corners; the camera should stop before the edge shows.
        simulate(240, InputState(right: true, down: true))
        shot("9-front-right-corner")
        simulate(360, InputState(left: true, down: true))
        shot("10-front-left-corner")
        size = CGSize(width: 402, height: 874)   // phone portrait
        world.viewAspect = Float(size.width / size.height)
        simulate(120, InputState())
        shot("11-portrait-front-left-corner")
        simulate(360, InputState(right: true))
        shot("12-portrait-front-right-corner")

        // Dust: a fresh scene, landscape, starting in open ground at the centre.
        world = PaperWorld()
        renderer.scene = world.scene
        renderer.pointOfView = world.cameraNode
        size = CGSize(width: 960, height: 560)
        world.viewAspect = Float(size.width / size.height)
        simulate(30, InputState())
        simulate(5, InputState(right: true))
        shot("13-dust-start")
        simulate(30, InputState(right: true))
        simulate(6, InputState(left: true))
        shot("14-dust-turn")
        simulate(60, InputState())
        simulate(1, InputState(jump: true))
        simulate(36, InputState())
        shot("15-dust-landing")

        // Slide to a stop: how far it keeps going after letting go at full speed.
        simulate(50, InputState(left: true))     // open ground between the centre and the left bushes
        let released = world.debugPosition.x
        simulate(60, InputState())
        print(String(format: "slide after release: %.2f units", released - world.debugPosition.x))

        // The cast: let everyone wander a while, then look around the board.
        world = PaperWorld()
        renderer.scene = world.scene
        renderer.pointOfView = world.cameraNode
        world.viewAspect = Float(size.width / size.height)
        simulate(300, InputState())
        shot("16-cast-centre")
        simulate(150, InputState(left: true))
        shot("17-cast-left")
        simulate(300, InputState(right: true))
        shot("18-cast-right")
        simulate(90, InputState(left: true, down: true))
        simulate(40, InputState())
        shot("19-cast-noticed")

        // Collision: a long random walk must never end up inside a tree trunk or (grounded) bush,
        // for the hero or any NPC, and characters shouldn't sink into each other.
        var worst: Float = .infinity
        var worstPair: Float = .infinity
        var npcTravel: Float = 0
        var lastNPC = world.npcs.map(\.character.position)
        var input = InputState()
        for frame in 0..<6000 {
            if frame % 40 == 0 {
                input = InputState(left: .random(), right: .random(), up: .random(), down: .random())
            }
            input.jump = frame % 170 == 0
            world.update(dt: dt, input: input)
            worst = min(worst, world.debugObstacleClearance)
            worstPair = min(worstPair, world.debugCharacterClearance)
            let now = world.npcs.map(\.character.position)
            npcTravel += zip(now, lastNPC).map { simd_length($0 - $1) }.reduce(0, +)
            lastNPC = now
        }
        print(String(format: "random walk, worst obstacle clearance: %.3f (negative = overlap)", worst))
        print(String(format: "random walk, worst character-to-character clearance: %.3f", worstPair))
        print(String(format: "NPCs walked %.1f units in total over %.0f s", npcTravel, 6000 * dt))
    }
}
#endif
