import UIKit

/// Keeps translation distinct from single-finger rotation while allowing a pinch.
@MainActor
final class OverviewPan: UIPanGestureRecognizer, UIGestureRecognizerDelegate {
    private let canStart: (CGPoint) -> Bool
    private let move: (CGPoint) -> Void

    init(touches: Int, canStart: @escaping (CGPoint) -> Bool, move: @escaping (CGPoint) -> Void) {
        self.canStart = canStart
        self.move = move
        super.init(target: nil, action: nil)
        minimumNumberOfTouches = touches
        maximumNumberOfTouches = touches
        delegate = self
        cancelsTouchesInView = false
        addTarget(self, action: #selector(moved))
    }

    func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
        let point = location(in: view)
        let offset = translation(in: view)
        return canStart(CGPoint(x: point.x - offset.x, y: point.y - offset.y))
    }

    func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer,
                           shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer) -> Bool {
        other is UIPinchGestureRecognizer
    }

    @objc private func moved() {
        guard state == .began || state == .changed else { return }
        move(translation(in: view))
        setTranslation(.zero, in: view)
    }
}
