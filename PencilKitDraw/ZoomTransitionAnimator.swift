/*
See the LICENSE.txt file for this sample’s licensing information.

Abstract:
A zoom-style push/pop transition that grows from (or shrinks back to)
a thumbnail's frame, used between the thumbnail grid and the drawing detail.
*/

import UIKit

final class ZoomTransitionAnimator: NSObject, UIViewControllerAnimatedTransitioning {

    enum Direction {
        case push
        case pop
    }

    private let direction: Direction

    /// The thumbnail's frame in window coordinates. The destination view grows from
    /// here on push, or shrinks to here on pop. If nil, falls back to the screen center.
    private let sourceFrameInWindow: CGRect?

    init(direction: Direction, sourceFrameInWindow: CGRect?) {
        self.direction = direction
        self.sourceFrameInWindow = sourceFrameInWindow
        super.init()
    }

    func transitionDuration(using transitionContext: UIViewControllerContextTransitioning?) -> TimeInterval {
        switch direction {
        case .push: return 0.55
        case .pop: return 0.4
        }
    }

    func animateTransition(using transitionContext: UIViewControllerContextTransitioning) {
        let containerView = transitionContext.containerView

        guard let fromVC = transitionContext.viewController(forKey: .from),
              let toVC = transitionContext.viewController(forKey: .to)
        else {
            transitionContext.completeTransition(false)
            return
        }

        let finalFrame: CGRect = transitionContext.finalFrame(for: direction == .push ? toVC : fromVC)
        let collapsedFrame: CGRect = {
            if let frameInWindow = sourceFrameInWindow {
                return containerView.convert(frameInWindow, from: nil)
            }
            // Fallback: a small square at the center if we couldn't find a source cell.
            let size = CGSize(width: 200, height: 200)
            return CGRect(x: finalFrame.midX - size.width / 2,
                          y: finalFrame.midY - size.height / 2,
                          width: size.width,
                          height: size.height)
        }()

        let duration = transitionDuration(using: transitionContext)

        switch direction {
        case .push:
            containerView.addSubview(toVC.view)
            // Start a touch smaller than the source frame so the pop into full size
            // feels like the cell is leaping off the grid.
            let punchedDownFrame = collapsedFrame.insetBy(dx: collapsedFrame.width * 0.06,
                                                          dy: collapsedFrame.height * 0.06)
            toVC.view.frame = punchedDownFrame
            toVC.view.alpha = 0
            toVC.view.layer.cornerRadius = 18
            toVC.view.layer.masksToBounds = true

            // Quick fade-in early in the animation so the destination is fully visible
            // by the time the spring kicks in, not waiting until it settles.
            UIView.animate(withDuration: 0.18, delay: 0, options: [.curveEaseOut]) {
                toVC.view.alpha = 1
            }

            UIView.animate(
                withDuration: duration,
                delay: 0,
                usingSpringWithDamping: 0.68,
                initialSpringVelocity: 0.95,
                options: [.curveEaseOut, .allowUserInteraction],
                animations: {
                    toVC.view.frame = finalFrame
                    toVC.view.layer.cornerRadius = 0
                },
                completion: { _ in
                    toVC.view.layer.masksToBounds = false
                    transitionContext.completeTransition(!transitionContext.transitionWasCancelled)
                }
            )

        case .pop:
            containerView.insertSubview(toVC.view, belowSubview: fromVC.view)
            toVC.view.frame = finalFrame
            fromVC.view.layer.masksToBounds = true

            UIView.animate(
                withDuration: duration,
                delay: 0,
                options: [.curveEaseInOut],
                animations: {
                    fromVC.view.frame = collapsedFrame
                    fromVC.view.alpha = 0
                    fromVC.view.layer.cornerRadius = 16
                },
                completion: { _ in
                    fromVC.view.alpha = 1
                    fromVC.view.layer.cornerRadius = 0
                    fromVC.view.layer.masksToBounds = false
                    transitionContext.completeTransition(!transitionContext.transitionWasCancelled)
                }
            )
        }
    }
}
