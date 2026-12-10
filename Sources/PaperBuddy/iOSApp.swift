#if os(iOS)
import SceneKit
import SwiftUI
import UIKit

/// Input written by the on-screen controls, read once per frame by the game view.
final class TouchInput {
    var stick = SIMD2<Float>(0, 0)   // x: right +, y: down (toward camera) +
    var jumpQueued = false
}

/// SCNView driving the simulation from a display link. Also accepts a hardware keyboard
/// (arrows / WASD / space), which works in the Simulator.
final class GameSCNViewIOS: SCNView {
    let world = PaperWorld()
    let touch: TouchInput
    private var keys = Set<UIKeyboardHIDUsage>()
    private var link: CADisplayLink?
    private var lastTimestamp: CFTimeInterval?

    init(touch: TouchInput) {
        self.touch = touch
        super.init(frame: .zero, options: nil)
        scene = world.scene
        pointOfView = world.cameraNode
        antialiasingMode = .multisampling4X
        rendersContinuously = true
        isPlaying = true
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override var canBecomeFirstResponder: Bool { true }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        if window != nil {
            becomeFirstResponder()
            if link == nil {
                let link = CADisplayLink(target: self, selector: #selector(step(_:)))
                link.add(to: .main, forMode: .common)
                self.link = link
            }
        } else {
            link?.invalidate()   // breaks the display link's retain on self
            link = nil
        }
    }

    override func pressesBegan(_ presses: Set<UIPress>, with event: UIPressesEvent?) {
        for press in presses {
            guard let key = press.key else { continue }
            if key.keyCode == .keyboardSpacebar { touch.jumpQueued = true }
            keys.insert(key.keyCode)
        }
    }

    override func pressesEnded(_ presses: Set<UIPress>, with event: UIPressesEvent?) {
        for press in presses { if let key = press.key { keys.remove(key.keyCode) } }
    }

    override func pressesCancelled(_ presses: Set<UIPress>, with event: UIPressesEvent?) {
        pressesEnded(presses, with: event)
    }

    @objc private func step(_ link: CADisplayLink) {
        let dt = Float(min(1.0 / 20.0, link.timestamp - (lastTimestamp ?? link.timestamp)))
        lastTimestamp = link.timestamp

        let threshold: Float = 0.35
        var input = InputState()
        input.left = touch.stick.x < -threshold || keys.contains(.keyboardLeftArrow) || keys.contains(.keyboardA)
        input.right = touch.stick.x > threshold || keys.contains(.keyboardRightArrow) || keys.contains(.keyboardD)
        input.up = touch.stick.y < -threshold || keys.contains(.keyboardUpArrow) || keys.contains(.keyboardW)
        input.down = touch.stick.y > threshold || keys.contains(.keyboardDownArrow) || keys.contains(.keyboardS)
        input.jump = touch.jumpQueued
        touch.jumpQueued = false
        if bounds.height > 0 { world.viewAspect = Float(bounds.width / bounds.height) }
        world.update(dt: dt, input: input)
    }
}

struct GameViewIOS: UIViewRepresentable {
    let touch: TouchInput
    func makeUIView(context: Context) -> GameSCNViewIOS { GameSCNViewIOS(touch: touch) }
    func updateUIView(_ uiView: GameSCNViewIOS, context: Context) {}
}

/// Drag anywhere inside the pad; the knob follows your thumb and sets the stick direction.
struct Joystick: View {
    let touch: TouchInput
    @State private var knob: CGSize = .zero
    private let radius: CGFloat = 60

    var body: some View {
        ZStack {
            Circle().fill(.white.opacity(0.25))
                .overlay(Circle().stroke(.white.opacity(0.8), lineWidth: 3))
            Circle().fill(.white.opacity(0.9))
                .frame(width: 56, height: 56)
                .shadow(radius: 3, y: 2)
                .offset(knob)
        }
        .frame(width: radius * 2, height: radius * 2)
        .contentShape(Circle())
        .gesture(
            DragGesture(minimumDistance: 0)
                .onChanged { value in
                    var v = CGSize(width: value.location.x - radius, height: value.location.y - radius)
                    let len = max(1, hypot(v.width, v.height))
                    if len > radius { v = CGSize(width: v.width / len * radius, height: v.height / len * radius) }
                    knob = v
                    touch.stick = SIMD2(Float(v.width / radius), Float(v.height / radius))
                }
                .onEnded { _ in
                    knob = .zero
                    touch.stick = .zero
                }
        )
    }
}

struct ContentViewIOS: View {
    @State private var touch = TouchInput()

    var body: some View {
        ZStack(alignment: .bottom) {
            GameViewIOS(touch: touch).ignoresSafeArea()
            HStack(alignment: .bottom) {
                Joystick(touch: touch)
                Spacer()
                Button {
                    touch.jumpQueued = true
                } label: {
                    Text("Jump")
                        .font(.system(size: 18, weight: .heavy, design: .rounded))
                        .foregroundStyle(.white)
                        .frame(width: 88, height: 88)
                        .background(Circle().fill(Color(red: 0.88, green: 0.27, blue: 0.25)))
                        .overlay(Circle().stroke(.white, lineWidth: 4))
                        .shadow(radius: 3, y: 2)
                }
            }
            .padding(.horizontal, 28)
            .padding(.bottom, 28)
        }
    }
}

@main
struct PaperBuddyIOSApp: App {
    var body: some Scene {
        WindowGroup { ContentViewIOS() }
    }
}
#endif
