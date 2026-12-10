#if os(macOS)
import AppKit
import SceneKit
import SwiftUI

/// SCNView that owns the game loop and keyboard input.
final class GameSCNView: SCNView {
    let world = PaperWorld()
    private var keys = Set<UInt16>()
    private var jumpQueued = false
    private var timer: Timer?
    private var lastTick = CACurrentMediaTime()

    private enum Key {
        static let left: Set<UInt16> = [123, 0]    // ← A
        static let right: Set<UInt16> = [124, 2]   // → D
        static let down: Set<UInt16> = [125, 1]    // ↓ S
        static let up: Set<UInt16> = [126, 13]     // ↑ W
        static let space: UInt16 = 49
    }

    override init(frame: NSRect, options: [String: Any]? = nil) {
        super.init(frame: frame, options: options)
        scene = world.scene
        pointOfView = world.cameraNode
        antialiasingMode = .multisampling4X
        rendersContinuously = true
        isPlaying = true

        let timer = Timer(timeInterval: 1.0 / 120.0, repeats: true) { [weak self] _ in self?.tick() }
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    deinit { timer?.invalidate() }

    override var acceptsFirstResponder: Bool { true }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        window?.makeFirstResponder(self)
    }

    override func mouseDown(with event: NSEvent) {
        window?.makeFirstResponder(self)
    }

    override func keyDown(with event: NSEvent) {
        if event.keyCode == Key.space && !event.isARepeat { jumpQueued = true }
        keys.insert(event.keyCode)
    }

    override func keyUp(with event: NSEvent) {
        keys.remove(event.keyCode)
    }

    private func tick() {
        let now = CACurrentMediaTime()
        let dt = Float(min(1.0 / 20.0, now - lastTick))
        lastTick = now

        var input = InputState()
        input.left = !keys.isDisjoint(with: Key.left)
        input.right = !keys.isDisjoint(with: Key.right)
        input.up = !keys.isDisjoint(with: Key.up)
        input.down = !keys.isDisjoint(with: Key.down)
        input.jump = jumpQueued
        jumpQueued = false
        if bounds.height > 0 { world.viewAspect = Float(bounds.width / bounds.height) }
        world.update(dt: dt, input: input)
    }
}

struct GameView: NSViewRepresentable {
    func makeNSView(context: Context) -> GameSCNView { GameSCNView(frame: .zero) }
    func updateNSView(_ nsView: GameSCNView, context: Context) {}
}

struct ContentView: View {
    var body: some View {
        ZStack(alignment: .bottomLeading) {
            GameView()
            Text("←/→ or A/D walk (watch the paper flip)  ·  ↑/↓ or W/S depth  ·  Space jump")
                .font(.system(size: 13, weight: .semibold, design: .rounded))
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
                .background(.thinMaterial, in: Capsule())
                .padding(16)
        }
    }
}
#endif
