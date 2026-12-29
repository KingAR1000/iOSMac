import Foundation
import GameController
import QuartzCore

/// A game controller as the Mac's mouse and keys, while a Mac is running (the mapping is in Core/GamepadMapping.swift).
@MainActor
final class Gamepad: NSObject {
    static let shared = Gamepad()

    private var observers: [NSObjectProtocol] = []
    private var pads: [GCExtendedGamepad] = []
    private var link: CADisplayLink?
    private var mode = GamepadMode.pointer
    private var keys: [UInt16: Int] = [:]      // how many buttons hold it down
    private var buttons: [Int32: Int] = [:]
    private var walking = Set<UInt16>()
    private var pointer = StepAccumulator(), wheel = StepAccumulator()
    private var lastTick: CFTimeInterval = 0

    func start() {
        guard observers.isEmpty else { return }
        GCController.controllers().forEach(attach)
        let center = NotificationCenter.default
        observers.append(center.addObserver(forName: .GCControllerDidConnect, object: nil, queue: .main) { note in
            guard let c = note.object as? GCController else { return }
            MainActor.assumeIsolated { Gamepad.shared.attach(c) }
        })
        observers.append(center.addObserver(forName: .GCControllerDidDisconnect, object: nil, queue: .main) { note in
            guard let c = note.object as? GCController else { return }
            MainActor.assumeIsolated { Gamepad.shared.detach(c) }
        })
        observers.append(center.addObserver(forName: UserDefaults.didChangeNotification, object: nil, queue: .main) { _ in
            MainActor.assumeIsolated { Gamepad.shared.readMode() }
        })
        readMode()
    }

    func stop() {
        observers.forEach(NotificationCenter.default.removeObserver)
        observers.removeAll()
        for pad in pads { forEachButton(of: pad) { _, input in input.pressedChangedHandler = nil } }
        pads.removeAll()
        releaseAll()
        updateLink()
    }

    /// Lets go of everything, as when the app is left with a button down.
    func releaseAll() {
        for code in keys.keys { iosmac_vm_key(code, 0) }
        for button in buttons.keys { iosmac_vm_mouse_button(button, 0) }
        keys.removeAll()
        buttons.removeAll()
        walking.removeAll()
        pointer.reset()
        wheel.reset()
    }

    private func readMode() {
        let now = UserDefaults.standard.string(forKey: GamepadMode.key).flatMap(GamepadMode.init) ?? .pointer
        guard now != mode else { return }
        releaseAll()
        mode = now
        updateLink()
    }

    private func attach(_ controller: GCController) {
        guard let pad = controller.extendedGamepad, !pads.contains(where: { $0 === pad }) else { return }
        pads.append(pad)
        IOSMacLog.log("input", "game controller: \(controller.vendorName ?? "?")")
        controller.handlerQueue = .main
        forEachButton(of: pad) { control, input in
            input.pressedChangedHandler = { _, _, pressed in
                MainActor.assumeIsolated { Gamepad.shared.button(control, pressed) }
            }
        }
        updateLink()
    }

    private func detach(_ controller: GCController) {
        pads.removeAll { $0 === controller.extendedGamepad }
        releaseAll()
        updateLink()
    }

    private func forEachButton(of pad: GCExtendedGamepad, _ body: (GamepadMapping.Control, GCControllerButtonInput) -> Void) {
        body(.a, pad.buttonA)
        body(.b, pad.buttonB)
        body(.x, pad.buttonX)
        body(.y, pad.buttonY)
        body(.l1, pad.leftShoulder)
        body(.r1, pad.rightShoulder)
        body(.l2, pad.leftTrigger)
        body(.r2, pad.rightTrigger)
        body(.up, pad.dpad.up)
        body(.down, pad.dpad.down)
        body(.left, pad.dpad.left)
        body(.right, pad.dpad.right)
        body(.menu, pad.buttonMenu)
        if let options = pad.buttonOptions { body(.options, options) }
        if let l3 = pad.leftThumbstickButton { body(.l3, l3) }
        if let r3 = pad.rightThumbstickButton { body(.r3, r3) }
    }

    private func button(_ control: GamepadMapping.Control, _ pressed: Bool) {
        guard let action = GamepadMapping.action(control, mode: mode) else { return }
        switch action {
        case .key(let code): count(&keys, code, pressed) { iosmac_vm_key(code, $0) }
        case .mouse(let n): count(&buttons, n, pressed) { iosmac_vm_mouse_button(n, $0) }
        }
    }

    /// Two buttons can mean the same: it goes up with the last of them. One let go that was not down here (pressed before
    /// the mode changed) is nothing.
    private func count<K>(_ down: inout [K: Int], _ k: K, _ pressed: Bool, _ send: (Int32) -> Void) {
        let n = down[k] ?? 0
        if pressed {
            down[k] = n + 1
            if n == 0 { send(1) }
        } else if n > 0 {
            down[k] = n > 1 ? n - 1 : nil
            if n == 1 { send(0) }
        }
    }

    /// The sticks are read as the screen refreshes, and only while there is a controller to read.
    private func updateLink() {
        if pads.isEmpty || mode == .off || observers.isEmpty {
            link?.invalidate()
            link = nil
        } else if link == nil {
            let l = CADisplayLink(target: self, selector: #selector(tick))
            l.preferredFrameRateRange = CAFrameRateRange(minimum: 30, maximum: 60, preferred: 60)
            l.add(to: .main, forMode: .common)
            link = l
            lastTick = 0
        }
    }

    @objc private func tick(_ link: CADisplayLink) {
        let time = Float(lastTick == 0 ? 1.0 / 60 : min(link.timestamp - lastTick, 0.1))
        lastTick = link.timestamp
        var left = (x: Float(0), y: Float(0)), right = left
        for pad in pads { // whichever is being pushed
            if abs(pad.leftThumbstick.xAxis.value) + abs(pad.leftThumbstick.yAxis.value) > abs(left.x) + abs(left.y) {
                left = (pad.leftThumbstick.xAxis.value, pad.leftThumbstick.yAxis.value)
            }
            if abs(pad.rightThumbstick.xAxis.value) + abs(pad.rightThumbstick.yAxis.value) > abs(right.x) + abs(right.y) {
                right = (pad.rightThumbstick.xAxis.value, pad.rightThumbstick.yAxis.value)
            }
        }
        if mode == .game {
            let now = GamepadMapping.walkKeys(x: left.x, y: left.y)
            for code in walking.subtracting(now) { count(&keys, code, false) { iosmac_vm_key(code, $0) } }
            for code in now.subtracting(walking) { count(&keys, code, true) { iosmac_vm_key(code, $0) } }
            walking = now
            move(right, time)
        } else {
            move(left, time)
            let s = GamepadMapping.speed(x: right.x, y: right.y, full: 60 * time)
            let steps = wheel.add(s.x, s.y)
            if steps.x != 0 || steps.y != 0 { iosmac_vm_mouse_scroll(steps.x, steps.y) }
        }
    }

    private func move(_ stick: (x: Float, y: Float), _ time: Float) {
        let s = GamepadMapping.speed(x: stick.x, y: stick.y, full: 900 * time)
        let steps = pointer.add(s.x, -s.y) // a stick's Y runs upward
        if steps.x != 0 || steps.y != 0 { iosmac_vm_mouse_move(steps.x, steps.y) }
    }
}
