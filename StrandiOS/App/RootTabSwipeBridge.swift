#if os(iOS)
import SwiftUI
import UIKit
import StrandDesign

/// Observes the tab host without putting a hit-testing overlay above its content. Admission happens
/// before the pan begins; rejected interior and vertical gestures remain with the original screen.
struct RootTabSwipeBridge: UIViewRepresentable {
    let tab: Int
    let atRoot: Bool
    let onSwipe: (Bool) -> Void

    func makeCoordinator() -> Coordinator { Coordinator(self) }
    func makeUIView(context: Context) -> Marker {
        let view = Marker()
        view.isUserInteractionEnabled = false
        view.coordinator = context.coordinator
        return view
    }
    func updateUIView(_ view: Marker, context: Context) {
        context.coordinator.configuration = self
        context.coordinator.install(from: view)
    }
    static func dismantleUIView(_ view: Marker, coordinator: Coordinator) { coordinator.detach() }

    final class Marker: UIView {
        weak var coordinator: Coordinator?
        override func didMoveToWindow() {
            super.didMoveToWindow()
            if window == nil { coordinator?.detach() }
            else { coordinator?.install(from: self) }
        }
    }

    final class Coordinator: NSObject, UIGestureRecognizerDelegate {
        var configuration: RootTabSwipeBridge
        private weak var marker: Marker?
        private weak var host: UIView?
        private lazy var pan = UIPanGestureRecognizer(target: self, action: #selector(handle(_:)))

        init(_ configuration: RootTabSwipeBridge) { self.configuration = configuration }

        func install(from marker: Marker) {
            self.marker = marker
            guard marker.window != nil else { return }
            var responder: UIResponder? = marker
            while let current = responder {
                if let controller = current as? UIViewController {
                    if host !== controller.view {
                        detach()
                        self.marker = marker
                        host = controller.view
                        pan.delegate = self
                        pan.maximumNumberOfTouches = 1
                        pan.cancelsTouchesInView = false
                        controller.view.addGestureRecognizer(pan)
                    }
                    pan.isEnabled = RootTabView.allowsRootTabSwipe(tab: configuration.tab,
                                                                 atRoot: configuration.atRoot)
                    return
                }
                responder = current.next
            }
        }

        func detach() {
            host?.removeGestureRecognizer(pan)
            host = nil
        }

        func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool {
            guard let marker, let host, let touched = touch.view,
                  touched.isDescendant(of: host), marker.bounds.contains(touch.location(in: marker)) else { return false }
            var view: UIView? = touched
            while let current = view, current !== host {
                if current is UIControl || current is UITabBar || current is NoopChartTouchSurface { return false }
                view = current.superview
            }
            return RootTabView.admitsRootTabSwipeStart(tab: configuration.tab, atRoot: configuration.atRoot,
                startX: touch.location(in: marker).x, width: marker.bounds.width)
        }

        func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
            guard let marker, let host,
                  RootTabView.allowsRootTabSwipe(tab: configuration.tab, atRoot: configuration.atRoot) else { return false }
            let velocity = pan.velocity(in: host)
            let start = pan.location(in: marker).x - pan.translation(in: marker).x
            return abs(velocity.x) > abs(velocity.y) * 1.6 &&
                RootTabView.admitsRootTabSwipeStart(tab: configuration.tab, atRoot: configuration.atRoot,
                                                  startX: start, width: marker.bounds.width)
        }

        // An admitted tab swipe owns the edge exclusively: simultaneous recognition could also
        // advance Today's selected date. Interior starts are rejected before recognition and vertical
        // motion fails shouldBegin, releasing the screen's ordinary scroll/day/chart recognizers.
        func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer,
                               shouldRecognizeSimultaneouslyWith otherGestureRecognizer: UIGestureRecognizer) -> Bool { false }

        func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer,
                               shouldBeRequiredToFailBy otherGestureRecognizer: UIGestureRecognizer) -> Bool {
            gestureRecognizer === pan && pan.isEnabled && !(otherGestureRecognizer.view is NoopChartTouchSurface)
        }

        @objc private func handle(_ recognizer: UIPanGestureRecognizer) {
            guard recognizer.state == .ended,
                  RootTabView.allowsRootTabSwipe(tab: configuration.tab, atRoot: configuration.atRoot) else { return }
            let translation = recognizer.translation(in: host)
            guard RootTabView.isHorizontalTabSwipe(dx: translation.x, dy: translation.y) else { return }
            configuration.onSwipe(translation.x < 0)
        }
    }
}
#endif
