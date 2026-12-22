import SwiftUI
import UIKit

/// Keeps horizontal drags on a row of controls from turning the enclosing native page.
/// Vertical movement fails recognition immediately so the surrounding list can still scroll.
struct HorizontalControlGesture: UIGestureRecognizerRepresentable {
    func makeCoordinator(converter: CoordinateSpaceConverter) -> Coordinator { Coordinator() }

    func makeUIGestureRecognizer(context: Context) -> UIPanGestureRecognizer {
        let recognizer = UIPanGestureRecognizer()
        recognizer.delegate = context.coordinator
        return recognizer
    }

    func updateUIGestureRecognizer(_ recognizer: UIPanGestureRecognizer, context: Context) {}
    func handleUIGestureRecognizerAction(_ recognizer: UIPanGestureRecognizer, context: Context) {}

    final class Coordinator: NSObject, UIGestureRecognizerDelegate {
        func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
            guard let pan = gestureRecognizer as? UIPanGestureRecognizer else { return false }
            let delta = pan.translation(in: nil)
            return abs(delta.x) > abs(delta.y)
        }
    }
}
