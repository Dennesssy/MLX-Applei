import AppKit

/// Spring animation configuration for fluid, Apple-style animations.
enum SpringAnimation {
    /// Default spring timing for most UI animations.
    static let defaultDuration = 0.35
    static let dampingRatio = 0.75
    static let response = 0.4
    
    /// Animate with spring timing.
    static func animate(
        duration: TimeInterval = defaultDuration,
        damping: CGFloat = dampingRatio,
        response: CGFloat = response,
        animations: () -> Void,
        completion: (() -> Void)? = nil
    ) {
        NSAnimationContext.runAnimationGroup({ context in
            context.duration = duration
            context.allowsImplicitAnimation = true
            context.timingFunction = CAMediaTimingFunction(
                controlPoints: Float(0.25), Float(0.1), Float(0.25), Float(1.0)
            )
            animations()
        }, completionHandler: {
            completion?()
        })
    }
    
    /// Quick fade in animation.
    static func fadeIn(_ view: NSView, duration: TimeInterval = 0.2) {
        view.isHidden = true
        view.alphaValue = 0
        animate(duration: duration) {
            view.isHidden = false
            view.animator().alphaValue = 1
        }
    }
    
    /// Quick fade out animation.
    static func fadeOut(_ view: NSView, duration: TimeInterval = 0.2, completion: (() -> Void)? = nil) {
        animate(duration: duration) {
            view.animator().alphaValue = 0
        }, completion: {
            view.isHidden = true
            completion?()
        }
    }
    
    /// Slide in from edge.
    static func slideIn(_ view: NSView, from edge: NSRectEdge, duration: TimeInterval = 0.3) {
        view.isHidden = true
        view.alphaValue = 0
        
        let initialOffset: CGFloat = 20
        switch edge {
        case .top:
            view.frame.origin.y -= initialOffset
        case .bottom:
            view.frame.origin.y += initialOffset
        case .left:
            view.frame.origin.x -= initialOffset
        case .right:
            view.frame.origin.x += initialOffset
        }
        
        animate(duration: duration) {
            view.isHidden = false
            view.alphaValue = 1
            // Reset to original frame
            switch edge {
            case .top:
                view.frame.origin.y += initialOffset
            case .bottom:
                view.frame.origin.y -= initialOffset
            case .left:
                view.frame.origin.x += initialOffset
            case .right:
                view.frame.origin.x -= initialOffset
            }
        }
    }
    
    /// Scale in with spring.
    static func scaleIn(_ view: NSView, from scale: CGFloat = 0.95, duration: TimeInterval = 0.25) {
        view.isHidden = true
        view.alphaValue = 0
        view.scaleUnitSquare(to: NSSize(width: scale, height: scale))
        
        animate(duration: duration) {
            view.isHidden = false
            view.alphaValue = 1
            view.scaleUnitSquare(to: NSSize(width: 1.0 / scale, height: 1.0 / scale))
        }
    }
}

/// Floating panel base class with spring animations.
class FloatingPanel: NSView {
    private let glassView: NSVisualEffectView
    private let shadowLayer: CALayer
    
    var isFloating = true
    var floatingOffset: CGFloat = 8
    
    override init(frame frameRect: NSRect) {
        glassView = NSVisualEffectView()
        shadowLayer = CALayer()
        super.init(frame: frameRect)
        setupPanel()
    }
    
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }
    
    private func setupPanel() {
        wantsLayer = true
        
        // Shadow layer for depth
        layer = shadowLayer
        shadowLayer.shadowColor = NSColor.black.cgColor
        shadowLayer.shadowOpacity = 0.15
        shadowLayer.shadowRadius = 16
        shadowLayer.shadowOffset = NSSize(width: 0, height: 8)
        
        // Glass effect
        glassView.material = .contentBlendMaterial
        glassView.blendingMode = .behindWindow
        glassView.wantsLayer = true
        glassView.layer?.cornerRadius = 12
        glassView.layer?.masksToBounds = true
        glassView.layer?.borderWidth = 0.5
        glassView.layer?.borderColor = NSColor.white.withAlphaComponent(0.2).cgColor
        glassView.translatesAutoresizingMaskIntoConstraints = false
        addSubview(glassView)
        
        NSLayoutConstraint.activate([
            glassView.topAnchor.constraint(equalTo: topAnchor),
            glassView.leadingAnchor.constraint(equalTo: leadingAnchor),
            glassView.trailingAnchor.constraint(equalTo: trailingAnchor),
            glassView.bottomAnchor.constraint(equalTo: bottomAnchor),
        ])
    }
    
    /// Animate panel appearance.
    func show(animated: Bool = true) {
        if animated {
            SpringAnimation.scaleIn(self)
        } else {
            isHidden = false
            alphaValue = 1
        }
    }
    
    /// Animate panel disappearance.
    func hide(animated: Bool = true, completion: (() -> Void)? = nil) {
        if animated {
            SpringAnimation.fadeOut(self, duration: 0.2) {
                completion?()
            }
        } else {
            isHidden = true
            completion?()
        }
    }
    
    /// Update floating position with animation.
    func updateFloatingOffset(_ offset: CGFloat, animated: Bool = true) {
        if animated {
            SpringAnimation.animate {
                floatingOffset = offset
                // Update constraints as needed
            }
        } else {
            floatingOffset = offset
        }
    }
}

/// Draggable floating view.
class DraggableFloatingView: FloatingPanel {
    private var isDragging = false
    private var dragStartLocation: NSPoint = .zero
    
    var onDrag: ((NSPoint) -> Void)?
    var onDragEnd: ((NSPoint) -> Void)?
    
    override func mouseDown(with event: NSEvent) {
        isDragging = true
        dragStartLocation = event.locationInWindow
    }
    
    override func mouseDragged(with event: NSEvent) {
        guard isDragging else { return }
        
        let delta = event.locationInWindow - dragStartLocation
        frame.origin = NSPoint(
            x: frame.origin.x + delta.x,
            y: frame.origin.y + delta.y
        )
        dragStartLocation = event.locationInWindow
        
        onDrag?(frame.origin)
    }
    
    override func mouseUp(with event: NSEvent) {
        isDragging = false
        onDragEnd?(frame.origin)
    }
}

/// Resizable floating view.
class ResizableFloatingView: DraggableFloatingView {
    private let resizeHandle: NSView
    private var isResizing = false
    private var minSize: NSSize
    private var maxSize: NSSize
    
    init(frame frameRect: NSRect, minSize: NSSize = NSSize(width: 200, height: 150), maxSize: NSSize = NSSize(width: 2000, height: 2000)) {
        self.minSize = minSize
        self.maxSize = maxSize
        resizeHandle = NSView()
        super.init(frame: frameRect)
        setupResizeHandle()
    }
    
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }
    
    private func setupResizeHandle() {
        resizeHandle.wantsLayer = true
        resizeHandle.layer?.cornerRadius = 4
        resizeHandle.translatesAutoresizingMaskIntoConstraints = false
        addSubview(resizeHandle)
        
        NSLayoutConstraint.activate([
            resizeHandle.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -8),
            resizeHandle.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -8),
            resizeHandle.widthAnchor.constraint(equalToConstant: 16),
            resizeHandle.heightAnchor.constraint(equalToConstant: 16),
        ])
        
        // Add resize cursor
        let trackingArea = NSTrackingArea(
            rect: NSRect(x: 0, y: 0, width: 16, height: 16),
            options: [.mouseEnteredAndExited, .activeInKeyWindow],
            owner: self,
            userInfo: nil
        )
        resizeHandle.addTrackingArea(trackingArea)
    }
    
    override func mouseDown(with event: NSEvent) {
        if resizeHandle.hitTest(event.locationInWindow) != nil {
            isResizing = true
        } else {
            super.mouseDown(with: event)
        }
    }
    
    override func mouseDragged(with event: NSEvent) {
        guard isResizing else {
            super.mouseDragged(with: event)
            return
        }
        
        let newWidth = max(minSize.width, min(maxSize.width, event.locationInWindow.x - frame.origin.x))
        let newHeight = max(minSize.height, min(maxSize.height, frame.origin.y + frame.height - event.locationInWindow.y))
        
        setFrameSize(NSSize(width: newWidth, height: newHeight))
        needsLayout = true
    }
    
    override func mouseUp(with event: NSEvent) {
        isResizing = false
        super.mouseUp(with: event)
    }
}

/// Helper for NSPoint arithmetic.
extension NSPoint {
    static func - (lhs: NSPoint, rhs: NSPoint) -> NSPoint {
        return NSPoint(x: lhs.x - rhs.x, y: lhs.y - rhs.y)
    }
    
    static func + (lhs: NSPoint, rhs: NSPoint) -> NSPoint {
        return NSPoint(x: lhs.x + rhs.x, y: lhs.y + rhs.y)
    }
}
