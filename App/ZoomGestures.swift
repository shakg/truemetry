import SwiftUI
import UIKit

/// Lets the two-finger recognizers run together, so a pinch can also move the photo.
final class SimultaneousGestureDelegate: NSObject, UIGestureRecognizerDelegate {
    func gestureRecognizer(_ g: UIGestureRecognizer, shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer) -> Bool {
        other is UIPinchGestureRecognizer || (other as? UIPanGestureRecognizer)?.minimumNumberOfTouches == 2
    }
}

/// Pinch to zoom. Reports the scale change since the last call and the point between
/// the fingers, in the view's own coordinates.
struct PinchGesture: UIGestureRecognizerRepresentable {
    var changed: (_ factor: Double, _ anchor: CGPoint) -> Void
    var ended: () -> Void

    func makeCoordinator(converter: CoordinateSpaceConverter) -> SimultaneousGestureDelegate {
        SimultaneousGestureDelegate()
    }

    func makeUIGestureRecognizer(context: Context) -> UIPinchGestureRecognizer {
        let r = UIPinchGestureRecognizer()
        r.delegate = context.coordinator
        return r
    }

    func handleUIGestureRecognizerAction(_ r: UIPinchGestureRecognizer, context: Context) {
        switch r.state {
        case .changed:
            // Two touches give a stable centre; with one finger lifted the centre jumps.
            guard r.numberOfTouches >= 2 else { return }
            changed(Double(r.scale), context.converter.localLocation)
            r.scale = 1
        case .ended, .cancelled, .failed:
            ended()
        default:
            break
        }
    }
}

/// Two-finger pan. Reports the movement since the last call.
struct TwoFingerPanGesture: UIGestureRecognizerRepresentable {
    var changed: (_ delta: CGSize) -> Void
    var ended: () -> Void

    func makeCoordinator(converter: CoordinateSpaceConverter) -> SimultaneousGestureDelegate {
        SimultaneousGestureDelegate()
    }

    func makeUIGestureRecognizer(context: Context) -> UIPanGestureRecognizer {
        let r = UIPanGestureRecognizer()
        r.minimumNumberOfTouches = 2
        r.maximumNumberOfTouches = 2
        r.delegate = context.coordinator
        return r
    }

    func handleUIGestureRecognizerAction(_ r: UIPanGestureRecognizer, context: Context) {
        switch r.state {
        case .changed:
            let t = r.translation(in: r.view)
            changed(CGSize(width: t.x, height: t.y))
            r.setTranslation(.zero, in: r.view)
        case .ended, .cancelled, .failed:
            ended()
        default:
            break
        }
    }
}
