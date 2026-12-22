import UIKit
import Combine

@MainActor
final class PhotoTransitionCoordinator: ObservableObject {
    private(set) var imageView: UIImageView?
    private(set) var backgroundView: UIView?
    private var flightStage: UIView?
    private var fullscreenFrame: CGRect = .zero
    private var thumbnailCornerRadius: CGFloat = 12
    private(set) var isAnimatingOpen = false
    
    var onOpenComplete: (() -> Void)?
    
    private var keyWindow: UIWindow? { Self.hostWindow }

    static var hostWindow: UIWindow? {
        UIApplication.shared.connectedScenes
            .compactMap { $0 as? UIWindowScene }
            .flatMap { $0.windows }
            .first { $0.isKeyWindow }
    }

    static var hostBounds: CGRect {
        hostWindow?.bounds ?? UIScreen.main.bounds
    }

    func animateOpen(image: UIImage, fromFrame: CGRect, fromTilt: PhotoThumbnailTilt? = nil, toFrame: CGRect,
                     fromCornerRadius: CGFloat = 12, completion: @escaping () -> Void) {
        guard let window = keyWindow else { completion(); return }
        fullscreenFrame = toFrame
        thumbnailCornerRadius = fromCornerRadius
        isAnimatingOpen = true
        
        let bg = UIView(frame: window.bounds)
        bg.backgroundColor = .black
        bg.alpha = 0
        bg.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        bg.isUserInteractionEnabled = false
        window.addSubview(bg)
        self.backgroundView = bg
        
        let iv = UIImageView(image: image)
        iv.contentMode = .scaleAspectFill
        iv.clipsToBounds = true
        iv.frame = fromFrame
        iv.layer.cornerRadius = fromCornerRadius
        iv.isUserInteractionEnabled = false
        if let fromTilt {
            let t = fromTilt.transform
            var rotation = t
            rotation.m14 = 0
            rotation.m24 = 0
            rotation.m34 = 0
            rotation.m44 = 1
            var perspective = CATransform3DIdentity
            perspective.m34 = abs(t.m33) > 1e-6 ? t.m34 / t.m33 : 0

            let stage = UIView(frame: window.bounds)
            stage.isUserInteractionEnabled = false
            let size = window.bounds.size
            stage.layer.anchorPoint = CGPoint(x: fromTilt.anchor.x / size.width, y: fromTilt.anchor.y / size.height)
            stage.layer.position = fromTilt.anchor
            stage.layer.sublayerTransform = perspective
            window.addSubview(stage)
            stage.addSubview(iv)
            flightStage = stage

            let d = CGPoint(x: fromTilt.anchor.x - iv.center.x, y: fromTilt.anchor.y - iv.center.y)
            iv.transform3D = CATransform3DConcat(
                CATransform3DConcat(CATransform3DMakeTranslation(-d.x, -d.y, 0), rotation),
                CATransform3DMakeTranslation(d.x, d.y, 0)
            )
        } else {
            window.addSubview(iv)
        }
        self.imageView = iv
        
        UIView.animate(
            withDuration: 0.3,
            delay: 0,
            usingSpringWithDamping: 0.88,
            initialSpringVelocity: 0.5,
            options: [.allowUserInteraction]
        ) {
            iv.transform3D = CATransform3DIdentity
            iv.bounds = CGRect(origin: .zero, size: toFrame.size)
            iv.center = CGPoint(x: toFrame.midX, y: toFrame.midY)
            iv.layer.cornerRadius = 0
            bg.alpha = 1
        } completion: { finished in
            self.isAnimatingOpen = false
            if finished {
                completion()
                self.onOpenComplete?()
                self.onOpenComplete = nil
            }
        }
    }

    func hideTransitionViews() {
        imageView?.isHidden = true
        backgroundView?.isHidden = true
    }

    func beginDrag(image: UIImage, currentFrame: CGRect) {
        if imageView == nil || backgroundView == nil {
            guard let window = keyWindow else { return }
            let bg = UIView(frame: window.bounds)
            bg.backgroundColor = .black
            bg.autoresizingMask = [.flexibleWidth, .flexibleHeight]
            bg.isUserInteractionEnabled = false
            window.addSubview(bg)
            self.backgroundView = bg
            
            let iv = UIImageView()
            iv.contentMode = .scaleAspectFill
            iv.clipsToBounds = true
            iv.isUserInteractionEnabled = false
            window.addSubview(iv)
            self.imageView = iv
        }
        
        imageView?.image = image
        
        if isAnimatingOpen {
            let presentationFrame = imageView?.layer.presentation()?.frame ?? currentFrame
            let presentationRadius = imageView?.layer.presentation()?.cornerRadius ?? 0
            let bgAlpha = CGFloat(backgroundView?.layer.presentation()?.opacity ?? 1)
            
            imageView?.layer.removeAllAnimations()
            backgroundView?.layer.removeAllAnimations()

            imageView?.transform3D = CATransform3DIdentity
            imageView?.frame = presentationFrame
            imageView?.layer.cornerRadius = presentationRadius
            backgroundView?.alpha = bgAlpha
            isAnimatingOpen = false
            onOpenComplete = nil
        } else {
            imageView?.frame = currentFrame
            imageView?.transform = .identity
            imageView?.layer.cornerRadius = 0
            backgroundView?.alpha = 1
        }
        
        imageView?.isHidden = false
        backgroundView?.isHidden = false
    }
    
    func updateDrag(translation: CGSize, scale: CGFloat, backgroundAlpha: CGFloat) {
        imageView?.transform = CGAffineTransform(scaleX: scale, y: scale)
            .translatedBy(x: translation.width / scale, y: translation.height / scale)
        backgroundView?.alpha = backgroundAlpha
    }

    func animateDismiss(toFrame: CGRect, completion: @escaping () -> Void) {
        UIView.animate(
            withDuration: 0.25,
            delay: 0,
            usingSpringWithDamping: 0.9,
            initialSpringVelocity: 0.3,
            options: [.allowUserInteraction]
        ) {
            self.imageView?.transform = .identity
            self.imageView?.frame = toFrame
            self.imageView?.layer.cornerRadius = self.thumbnailCornerRadius
            self.backgroundView?.alpha = 0
        } completion: { _ in
            self.cleanup()
            completion()
        }
    }
    
    func animateFadeOut(completion: @escaping () -> Void) {
        UIView.animate(
            withDuration: 0.22,
            delay: 0,
            options: [.curveEaseOut, .allowUserInteraction]
        ) {
            self.imageView?.alpha = 0
            self.backgroundView?.alpha = 0
        } completion: { _ in
            self.cleanup()
            completion()
        }
    }

    func animateSnapBack(completion: @escaping () -> Void) {
        UIView.animate(
            withDuration: 0.25,
            delay: 0,
            usingSpringWithDamping: 0.9,
            initialSpringVelocity: 0.3,
            options: [.allowUserInteraction]
        ) {
            self.imageView?.transform = .identity
            self.imageView?.frame = self.fullscreenFrame
            self.imageView?.layer.cornerRadius = 0
            self.backgroundView?.alpha = 1
        } completion: { _ in
            completion()
        }
    }

    func cleanup() {
        imageView?.removeFromSuperview()
        backgroundView?.removeFromSuperview()
        flightStage?.removeFromSuperview()
        imageView = nil
        backgroundView = nil
        flightStage = nil
        onOpenComplete = nil
    }
    
    deinit {
        let iv = imageView
        let bg = backgroundView
        let stage = flightStage
        DispatchQueue.main.async {
            iv?.removeFromSuperview()
            bg?.removeFromSuperview()
            stage?.removeFromSuperview()
        }
    }
}
