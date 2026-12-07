import UIKit
import UIKit.UIGestureRecognizerSubclass

@MainActor
final class MapTouchRecognizer: UIGestureRecognizer, UIGestureRecognizerDelegate {
    enum Movement {
        case rotate(CGFloat)
        case translate(CGPoint)
        case zoom(Float)
    }

    private enum Mode { case rotation, translation, zoom }

    private struct Sample {
        let center: CGPoint
        let span: CGFloat
    }

    private var contacts: [UITouch] = []
    private var initial: Sample?
    private var last: Sample?
    private var firstDown: TimeInterval = 0
    private var usedTwoFingers = false
    private var mode: Mode?
    private var pending = false
    private var sequence = 0
    weak var mapSurface: UIView?
    var move: ((Movement) -> Void)?

    func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool {
        guard let mapSurface, !mapSurface.isHidden else { return false }
        return mapSurface.bounds.contains(touch.location(in: mapSurface))
    }

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent) {
        if contacts.isEmpty {
            firstDown = event.timestamp
        }
        contacts.append(contentsOf: touches)
        guard contacts.count <= 2 else { finish(cancelled: true); return }
        if contacts.count == 2 {
            usedTwoFingers = true
            mode = nil
        }
        initial = sample()
        last = initial
    }

    override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent) {
        guard !pending else { return }
        pending = true
        let current = sequence
        let timestamp = event.timestamp
        // UIKit may deliver the changes to two contacts in separate callbacks.
        DispatchQueue.main.async { [weak self] in
            guard let self, sequence == current else { return }
            pending = false
            updateMovement(at: timestamp)
        }
    }

    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent) {
        updateMovement(at: event.timestamp)
        contacts.removeAll { touches.contains($0) }
        if contacts.isEmpty { finish(cancelled: false) }
    }

    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent) {
        finish(cancelled: true)
    }

    override func reset() {
        super.reset()
        sequence += 1
        contacts.removeAll()
        initial = nil
        last = nil
        usedTwoFingers = false
        mode = nil
        pending = false
    }

    private func sample() -> Sample? {
        guard let first = contacts.first?.location(in: view) else { return nil }
        guard contacts.count == 2 else { return Sample(center: first, span: 0) }
        let second = contacts[1].location(in: view)
        return Sample(center: CGPoint(x: (first.x + second.x) / 2, y: (first.y + second.y) / 2),
                      span: hypot(first.x - second.x, first.y - second.y))
    }

    private func updateMovement(at timestamp: TimeInterval) {
        guard state == .possible || state == .began || state == .changed,
              contacts.count == (usedTwoFingers ? 2 : 1),
              let initial, let last, let current = sample() else { return }
        if mode == nil {
            let travel = hypot(current.center.x - initial.center.x, current.center.y - initial.center.y)
            if usedTwoFingers {
                let spread = abs(current.span - initial.span)
                guard max(travel, spread) >= 8 else { return }
                mode = spread > travel ? .zoom : .translation
            } else {
                // Give the second finger time to land before starting a rotation.
                guard timestamp - firstDown >= 0.08, travel >= 8 else { return }
                mode = .rotation
            }
        }
        let delta = CGPoint(x: current.center.x - last.center.x, y: current.center.y - last.center.y)
        let movement: Movement
        switch mode {
        case .rotation where delta.x != 0:
            movement = .rotate(delta.x)
        case .translation where delta != .zero:
            movement = .translate(delta)
        case .zoom where last.span > 1 && current.span > 1 && last.span != current.span:
            movement = .zoom(Float(current.span / last.span))
        default:
            return
        }
        self.last = current
        state = state == .possible ? .began : .changed
        move?(movement)
    }

    private func finish(cancelled: Bool) {
        if state == .possible { state = .failed }
        else if state == .began || state == .changed { state = cancelled ? .cancelled : .ended }
    }
}
