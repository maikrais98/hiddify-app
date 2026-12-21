import Flutter
import UIKit

private enum BlizzardNativePalette {
    static let background = UIColor(red: 7 / 255, green: 18 / 255, blue: 31 / 255, alpha: 1)
    static let surface = UIColor(red: 16 / 255, green: 35 / 255, blue: 47 / 255, alpha: 1)
    static let primary = UIColor(red: 242 / 255, green: 246 / 255, blue: 245 / 255, alpha: 1)
    static let accent = UIColor(red: 141 / 255, green: 222 / 255, blue: 216 / 255, alpha: 1)
}

private enum BlizzardNativeGlassAppearance {
    static var usesOpaqueFallback: Bool {
        UIAccessibility.isReduceTransparencyEnabled || UIAccessibility.isDarkerSystemColorsEnabled
    }

    static func apply(to materialView: UIVisualEffectView, opaqueColor: UIColor, contentSurface: Bool = false) {
        if usesOpaqueFallback {
            materialView.effect = nil
            materialView.backgroundColor = opaqueColor
        } else if contentSurface {
            materialView.effect = nil
            materialView.backgroundColor = BlizzardNativePalette.surface
        } else if #available(iOS 26.0, *) {
            materialView.backgroundColor = .clear
            materialView.effect = UIGlassEffect(style: .clear)
        } else {
            materialView.backgroundColor = .clear
            materialView.effect = UIBlurEffect(style: .systemMaterial)
        }
    }

    static func buttonConfiguration(opaqueColor: UIColor) -> UIButton.Configuration {
        var configuration: UIButton.Configuration
        if usesOpaqueFallback {
            configuration = .plain()
            configuration.background.backgroundColor = opaqueColor
        } else if #available(iOS 26.0, *) {
            configuration = .clearGlass()
        } else {
            configuration = .plain()
            configuration.background.visualEffect = UIBlurEffect(style: .systemMaterial)
        }
        configuration.cornerStyle = .capsule
        return configuration
    }
}

/// The actual Apple material; Flutter retains the action and its semantics.
final class BlizzardNativeGlassFactory: NSObject, FlutterPlatformViewFactory {
    func createArgsCodec() -> FlutterMessageCodec & NSObjectProtocol {
        FlutterStandardMessageCodec.sharedInstance()
    }

    func create(withFrame frame: CGRect, viewIdentifier viewId: Int64, arguments args: Any?) -> FlutterPlatformView {
        let values = args as? [String: Any] ?? [:]
        let radius = (values["radius"] as? NSNumber)?.doubleValue ?? 0
        return BlizzardNativeGlassPlatformView(
            frame: frame, radius: radius,
            lens: values["lens"] as? Bool ?? false,
            contentSurface: values["contentSurface"] as? Bool ?? false
        )
    }
}

private final class BlizzardNativeGlassPlatformView: NSObject, FlutterPlatformView {
    private let material: BlizzardNativeGlassMaterial

    init(frame: CGRect, radius: Double, lens: Bool, contentSurface: Bool) {
        material = BlizzardNativeGlassMaterial(frame: frame, radius: radius, lens: lens, contentSurface: contentSurface)
        super.init()
    }

    func view() -> UIView { material }
}

final class BlizzardNativeGlassMaterial: UIVisualEffectView {
    private let contentSurface: Bool
    private var transparencyObserver: NSObjectProtocol?
    private var contrastObserver: NSObjectProtocol?

    init(frame: CGRect, radius: Double, lens _: Bool, contentSurface: Bool = false) {
        self.contentSurface = contentSurface
        super.init(effect: nil)
        self.frame = frame
        overrideUserInterfaceStyle = .dark
        layer.cornerRadius = radius.isFinite ? CGFloat(max(0, radius)) : 0
        layer.cornerCurve = .continuous
        clipsToBounds = true
        isUserInteractionEnabled = false
        isAccessibilityElement = false
        accessibilityElementsHidden = true
        accessibilityIdentifier = "app.blizzard.native-glass"
        updateMaterial()
        transparencyObserver = NotificationCenter.default.addObserver(
            forName: UIAccessibility.reduceTransparencyStatusDidChangeNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in self?.updateMaterial() }
        contrastObserver = NotificationCenter.default.addObserver(
            forName: UIAccessibility.darkerSystemColorsStatusDidChangeNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in self?.updateMaterial() }
    }

    required init?(coder: NSCoder) { return nil }

    deinit {
        if let transparencyObserver { NotificationCenter.default.removeObserver(transparencyObserver) }
        if let contrastObserver { NotificationCenter.default.removeObserver(contrastObserver) }
    }

    private func updateMaterial() {
        BlizzardNativeGlassAppearance.apply(
            to: self, opaqueColor: BlizzardNativePalette.background, contentSurface: contentSurface
        )
    }
}

final class BlizzardNativeConnectionControlFactory: NSObject, FlutterPlatformViewFactory {
    private let messenger: FlutterBinaryMessenger

    init(messenger: FlutterBinaryMessenger) {
        self.messenger = messenger
        super.init()
    }

    func createArgsCodec() -> FlutterMessageCodec & NSObjectProtocol {
        FlutterStandardMessageCodec.sharedInstance()
    }

    func create(
        withFrame frame: CGRect,
        viewIdentifier viewId: Int64,
        arguments args: Any?
    ) -> FlutterPlatformView {
        BlizzardNativeConnectionControlPlatformView(
            frame: frame,
            viewIdentifier: viewId,
            arguments: args,
            messenger: messenger
        )
    }
}

private final class BlizzardNativeConnectionControlPlatformView: NSObject, FlutterPlatformView {
    private let host: BlizzardNativeConnectionControlHostView
    private var channel: FlutterMethodChannel?

    init(
        frame: CGRect,
        viewIdentifier viewId: Int64,
        arguments: Any?,
        messenger: FlutterBinaryMessenger
    ) {
        let methodChannel = FlutterMethodChannel(
            name: "app.blizzard/native-connection-control/\(viewId)",
            binaryMessenger: messenger
        )
        channel = methodChannel
        host = BlizzardNativeConnectionControlHostView(frame: frame, arguments: arguments) { [weak methodChannel] in
            methodChannel?.invokeMethod("pressed", arguments: nil)
        }
        super.init()

        methodChannel.setMethodCallHandler { [weak self] call, result in
            guard let self else {
                result(nil)
                return
            }
            guard call.method == "update" else {
                result(FlutterMethodNotImplemented)
                return
            }
            guard self.host.apply(arguments: call.arguments) else {
                result(FlutterError(
                    code: "invalid_state",
                    message: "Expected enabled, visible, interactionAllowed, label, and connectionState.",
                    details: nil
                ))
                return
            }
            result(nil)
        }
    }

    deinit {
        channel?.setMethodCallHandler(nil)
    }

    func view() -> UIView { host }
}

final class BlizzardNativeConnectionControlHostView: UIView {
    let button = UIButton(type: .system)
    var connectionState: String { state.connectionState }

    private static let powerSymbolConfiguration = UIImage.SymbolConfiguration(
        pointSize: 48,
        weight: .medium,
        scale: .medium
    )

    private var state: BlizzardNativeConnectionControlState
    private let onPress: () -> Void
    private var transparencyObserver: NSObjectProtocol?
    private var contrastObserver: NSObjectProtocol?

    init(frame: CGRect, arguments: Any?, onPress: @escaping () -> Void) {
        let initialState = BlizzardNativeConnectionControlState(arguments: arguments) ?? .fallback
        state = initialState
        self.onPress = onPress
        super.init(frame: frame)

        backgroundColor = .clear
        overrideUserInterfaceStyle = .dark
        clipsToBounds = false
        isAccessibilityElement = false
        accessibilityIdentifier = "app.blizzard.native-connection-control"

        button.frame = bounds
        button.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        button.backgroundColor = .clear
        button.tintColor = BlizzardNativePalette.primary
        button.isAccessibilityElement = true
        button.accessibilityIdentifier = "app.blizzard.native-connection-button"
        button.addTarget(self, action: #selector(handlePress), for: .touchUpInside)

        addSubview(button)

        updateAppearance()
        apply(state: initialState)
        transparencyObserver = NotificationCenter.default.addObserver(
            forName: UIAccessibility.reduceTransparencyStatusDidChangeNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in self?.updateAppearance() }
        contrastObserver = NotificationCenter.default.addObserver(
            forName: UIAccessibility.darkerSystemColorsStatusDidChangeNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in self?.updateAppearance() }
    }

    required init?(coder: NSCoder) { return nil }

    override func layoutSubviews() {
        super.layoutSubviews()
        button.frame = bounds
    }

    deinit {
        if let transparencyObserver { NotificationCenter.default.removeObserver(transparencyObserver) }
        if let contrastObserver { NotificationCenter.default.removeObserver(contrastObserver) }
    }

    @discardableResult
    func apply(arguments: Any?) -> Bool {
        guard let state = BlizzardNativeConnectionControlState(arguments: arguments) else { return false }
        apply(state: state)
        return true
    }

    private func apply(state: BlizzardNativeConnectionControlState) {
        self.state = state
        isHidden = !state.visible
        isUserInteractionEnabled = state.visible && state.interactionAllowed
        accessibilityElementsHidden = !state.visible || !state.interactionAllowed
        button.isEnabled = state.enabled
        button.accessibilityLabel = state.label
        let foregroundColor = state.connectionState == "connected" ? BlizzardNativePalette.accent : BlizzardNativePalette.primary
        if button.tintColor != foregroundColor {
            button.tintColor = foregroundColor
        }
        if var configuration = button.configuration,
           configuration.baseForegroundColor != foregroundColor {
            configuration.baseForegroundColor = foregroundColor
            button.configuration = configuration
        }
    }

    @objc private func handlePress() {
        guard state.enabled, state.visible, state.interactionAllowed else { return }
        onPress()
    }

    private func updateAppearance() {
        var configuration = BlizzardNativeGlassAppearance.buttonConfiguration(
            opaqueColor: BlizzardNativePalette.surface
        )
        configuration.image = UIImage(systemName: "power")
        configuration.preferredSymbolConfigurationForImage = Self.powerSymbolConfiguration
        configuration.baseForegroundColor = state.connectionState == "connected"
            ? BlizzardNativePalette.accent
            : BlizzardNativePalette.primary
        button.configuration = configuration
    }
}

struct BlizzardNativeConnectionControlState {
    let enabled: Bool
    let visible: Bool
    let interactionAllowed: Bool
    let label: String
    let connectionState: String

    init?(arguments: Any?) {
        guard
            let values = arguments as? [String: Any],
            let enabled = Self.boolean(values["enabled"]),
            let visible = Self.boolean(values["visible"]),
            let interactionAllowed = Self.boolean(values["interactionAllowed"]),
            let label = values["label"] as? String,
            let connectionState = values["connectionState"] as? String,
            Self.supportedConnectionStates.contains(connectionState)
        else { return nil }

        self.enabled = enabled
        self.visible = visible
        self.interactionAllowed = interactionAllowed
        self.label = label
        self.connectionState = connectionState
    }

    private init(enabled: Bool, visible: Bool, interactionAllowed: Bool, label: String, connectionState: String) {
        self.enabled = enabled
        self.visible = visible
        self.interactionAllowed = interactionAllowed
        self.label = label
        self.connectionState = connectionState
    }

    static let fallback = BlizzardNativeConnectionControlState(
        enabled: false,
        visible: false,
        interactionAllowed: false,
        label: "",
        connectionState: "pending"
    )

    private static let supportedConnectionStates = Set([
        "connected",
        "disconnected",
        "connecting",
        "disconnecting",
        "error",
        "pending",
    ])

    private static func boolean(_ value: Any?) -> Bool? {
        guard
            let number = value as? NSNumber,
            CFGetTypeID(number) == CFBooleanGetTypeID()
        else { return nil }
        return number.boolValue
    }
}

/// Aurora's dock uses native controls and material. Flutter owns the selected route.
final class BlizzardNativeTabBarFactory: NSObject, FlutterPlatformViewFactory {
    private let messenger: FlutterBinaryMessenger

    init(messenger: FlutterBinaryMessenger) {
        self.messenger = messenger
        super.init()
    }

    func createArgsCodec() -> FlutterMessageCodec & NSObjectProtocol {
        FlutterStandardMessageCodec.sharedInstance()
    }

    func create(
        withFrame frame: CGRect,
        viewIdentifier viewId: Int64,
        arguments args: Any?
    ) -> FlutterPlatformView {
        BlizzardNativeTabBarPlatformView(
            frame: frame,
            viewIdentifier: viewId,
            arguments: args,
            messenger: messenger
        )
    }
}

private final class BlizzardNativeTabBarPlatformView: NSObject, FlutterPlatformView {
    private let host: BlizzardNativeTabBarHostView
    private var channel: FlutterMethodChannel?

    init(
        frame: CGRect,
        viewIdentifier viewId: Int64,
        arguments: Any?,
        messenger: FlutterBinaryMessenger
    ) {
        let methodChannel = FlutterMethodChannel(
            name: "app.blizzard/native-tab-bar/\(viewId)",
            binaryMessenger: messenger
        )
        channel = methodChannel
        host = BlizzardNativeTabBarHostView(
            frame: frame,
            arguments: arguments
        ) { [weak methodChannel] index in
            methodChannel?.invokeMethod("select", arguments: ["index": index])
        }
        super.init()

        methodChannel.setMethodCallHandler { [weak self] call, result in
            guard let self else {
                result(nil)
                return
            }
            guard call.method == "update" else {
                result(FlutterMethodNotImplemented)
                return
            }
            guard self.host.apply(arguments: call.arguments) else {
                result(FlutterError(
                    code: "invalid_state",
                    message: "Invalid Aurora dock state.",
                    details: nil
                ))
                return
            }
            result(nil)
        }
    }

    deinit {
        channel?.setMethodCallHandler(nil)
    }

    func view() -> UIView { host }
}

final class BlizzardNativeTabBarHostView: UIView {
    let tabBar: BlizzardNativeTabBarControl

    init(
        frame: CGRect,
        arguments: Any?,
        onSelection: @escaping (Int) -> Void
    ) {
        let state = BlizzardNativeTabBarState(arguments: arguments) ?? .fallback
        tabBar = BlizzardNativeTabBarControl(frame: CGRect(origin: .zero, size: frame.size), state: state, onSelection: onSelection)
        super.init(frame: frame)

        backgroundColor = .clear
        clipsToBounds = false
        isAccessibilityElement = false
        accessibilityElementsHidden = false
        addSubview(tabBar)
    }

    required init?(coder: NSCoder) { return nil }

    override func layoutSubviews() {
        super.layoutSubviews()
        let width = min(bounds.width, tabBar.preferredWidth)
        tabBar.frame = CGRect(x: (bounds.width - width) / 2, y: 0, width: width, height: bounds.height)
    }

    @discardableResult
    func apply(arguments: Any?) -> Bool {
        guard let state = BlizzardNativeTabBarState(arguments: arguments) else { return false }
        tabBar.apply(state: state)
        setNeedsLayout()
        return true
    }
}

final class BlizzardNativeTabBarControl: UIView {
    private static let inset: CGFloat = 5
    private static let gap: CGFloat = 8
    private static let circleSize: CGFloat = 44
    private static let circleOuterInset: CGFloat = 6
    private static let standardWidth: CGFloat = 230
    private static let largeTextWidth: CGFloat = 266

    private let material = BlizzardNativeGlassMaterial(frame: .zero, radius: 0, lens: false)
    private let shade = UIView()
    private let inactiveRing = UIView()
    private let indicator = BlizzardNativeDockIndicator(frame: .zero)
    private let buttons = [BlizzardNativeTabButton(symbol: "house"), BlizzardNativeTabButton(symbol: "gearshape")]
    private let onSelection: (Int) -> Void
    private var state: BlizzardNativeTabBarState

    var preferredWidth: CGFloat {
        let defaultSize = BlizzardNativeTabBarState.defaultFontSize
        let growth = max(0, (state.fontSize - defaultSize) / defaultSize)
        let scaledWidth = Self.standardWidth + growth * (Self.largeTextWidth - Self.standardWidth)
        let controlsWidth = buttons.map(\.preferredWidth).max() ?? 0
        return max(scaledWidth, controlsWidth + Self.fixedWidth)
    }

    private static var fixedWidth: CGFloat { 2 * inset + gap + circleSize + circleOuterInset }

    init(
        frame: CGRect,
        state: BlizzardNativeTabBarState,
        onSelection: @escaping (Int) -> Void
    ) {
        self.state = state
        self.onSelection = onSelection
        super.init(frame: frame)

        backgroundColor = .clear
        isAccessibilityElement = false
        accessibilityIdentifier = "app.blizzard.native-tab-bar"
        material.layer.borderWidth = 1
        material.layer.borderColor = UIColor.white.withAlphaComponent(0.13).cgColor
        shade.backgroundColor = UIColor(white: 0.04, alpha: 0.83)
        shade.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        material.contentView.addSubview(shade)
        addSubview(material)

        inactiveRing.backgroundColor = UIColor.black.withAlphaComponent(0.20)
        inactiveRing.layer.borderWidth = 1
        inactiveRing.layer.borderColor = UIColor.white.withAlphaComponent(0.12).cgColor
        inactiveRing.layer.cornerRadius = Self.circleSize / 2
        inactiveRing.isUserInteractionEnabled = false
        addSubview(inactiveRing)
        addSubview(indicator)

        for (index, button) in buttons.enumerated() {
            button.tag = index
            button.accessibilityIdentifier = "app.blizzard.native-tab-bar.\(index)"
            button.addTarget(self, action: #selector(selectDestination(_:)), for: .touchUpInside)
            addSubview(button)
        }
        accessibilityElements = buttons
        apply(state: state)
    }

    required init?(coder: NSCoder) { return nil }

    override func layoutSubviews() {
        super.layoutSubviews()
        guard bounds.width >= Self.fixedWidth + Self.circleSize, bounds.height >= Self.circleSize + 2 * Self.inset
        else { return }
        material.frame = bounds
        material.layer.cornerRadius = bounds.height / 2
        shade.frame = material.contentView.bounds

        let activeWidth = bounds.width - Self.fixedWidth
        for (index, button) in buttons.enumerated() {
            let selected = index == state.selectedIndex
            let width = selected ? activeWidth : Self.circleSize
            let height = selected ? bounds.height - 2 * Self.inset : Self.circleSize
            let leading: CGFloat
            if index == 0 {
                leading = Self.inset + (selected ? 0 : Self.circleOuterInset)
            } else {
                let firstWidth = selected ? Self.circleSize + Self.circleOuterInset : activeWidth
                leading = Self.inset + firstWidth + Self.gap
            }
            let x = state.rightToLeft ? bounds.width - leading - width : leading
            button.frame = CGRect(x: x, y: (bounds.height - height) / 2, width: width, height: height)
            if selected {
                indicator.frame = button.frame
                indicator.layer.cornerRadius = height / 2
            } else {
                inactiveRing.frame = button.frame
            }
            button.setNeedsLayout()
            button.layoutIfNeeded()
        }
        for button in buttons {
            button.alignInk(with: indicator.frame)
        }
    }

    func apply(state: BlizzardNativeTabBarState) {
        let selectionChanged = state.selectedIndex != self.state.selectedIndex
        let geometryChanged = state.fontSize != self.state.fontSize
            || state.rightToLeft != self.state.rightToLeft
            || state.titles != self.state.titles
        let reduceMotion = state.reduceMotion || UIAccessibility.isReduceMotionEnabled
        let previousIndicator = indicator.layer.presentation()?.frame ?? indicator.frame
        let previousRingCenter = inactiveRing.layer.presentation()?.position.x ?? inactiveRing.center.x
        let previousIconCenters = buttons.map(\.visibleIconCenterX)
        self.state = state
        overrideUserInterfaceStyle = state.dark ? .dark : .light

        // Button hit regions and accessibility follow the committed route immediately.
        UIView.performWithoutAnimation {
            for (index, button) in buttons.enumerated() {
                button.update(
                    title: state.titles[index], fontSize: state.fontSize,
                    selected: index == state.selectedIndex, rightToLeft: state.rightToLeft
                )
            }
            indicator.backgroundColor = state.tintColor
            setNeedsLayout()
            layoutIfNeeded()
        }
        guard selectionChanged || reduceMotion || geometryChanged else { return }
        indicator.layer.removeAnimation(forKey: BlizzardNativeDockMotion.key)
        inactiveRing.layer.removeAnimation(forKey: BlizzardNativeDockMotion.key)
        buttons.forEach { $0.stopMotion() }
        guard selectionChanged, !reduceMotion, !geometryChanged, window != nil,
              let motion = BlizzardNativeDockMotion(from: previousIndicator, to: indicator.frame, within: bounds)
        else { return }
        let start = CACurrentMediaTime()
        motion.animate(indicator.layer, start: start)
        motion.slide(inactiveRing.layer, from: previousRingCenter, start: start)
        for (index, button) in buttons.enumerated() {
            button.animateInk(motion, fromIconCenter: previousIconCenters[index], start: start)
        }
        let selected = state.selectedIndex
        let neighbor = 1 - selected
        buttons[selected].revealTitle(
            motion, fromIconCenter: previousIconCenters[selected], beside: buttons[neighbor],
            fromNeighborCenter: previousIconCenters[neighbor], start: start
        )
    }

    @objc private func selectDestination(_ button: UIButton) {
        onSelection(button.tag)
    }
}

private final class BlizzardNativeDockIndicator: UIView {
    override class var layerClass: AnyClass { CAGradientLayer.self }

    override init(frame: CGRect) {
        super.init(frame: frame)
        isUserInteractionEnabled = false
        let gradient = layer as! CAGradientLayer
        gradient.colors = [UIColor.white.withAlphaComponent(0.22).cgColor, UIColor.clear.cgColor]
        clipsToBounds = true
    }

    required init?(coder: NSCoder) { return nil }
}

private struct BlizzardNativeDockMotion {
    static let key = "dockSelection"
    static let titleSlideKey = "dockTitlePosition"
    private static let duration: CFTimeInterval = 0.36
    private static let stretchedAt = 0.32
    private static let settleOvershoot: CGFloat = 3
    private static let firstSlideControlX: Float = 0.42
    private static let secondSlideControlX: Float = 0.58
    private static let titleClearance: CGFloat = 8

    private let frames: [CGRect]

    init?(from previous: CGRect, to target: CGRect, within dock: CGRect) {
        guard !previous.isEmpty, !target.isEmpty, previous != target else { return nil }
        let stretched = previous.union(target)
        let direction: CGFloat = target.midX > previous.midX ? 1 : -1
        let overshoot = target.offsetBy(dx: direction * Self.settleOvershoot, dy: 0)
        let settle = dock.contains(overshoot) ? overshoot : target
        frames = [previous, stretched, settle, target]
    }

    func animate(_ layer: CALayer, start: CFTimeInterval, originX: CGFloat = 0) {
        let position = keyframes("position.x", values: frames.map { $0.midX - originX })
        let width = keyframes("bounds.size.width", values: frames.map(\.width))
        let transition = CAAnimationGroup()
        transition.animations = [position, width]
        transition.duration = Self.duration
        transition.beginTime = layer.convertTime(start, from: nil)
        transition.fillMode = .backwards
        layer.add(transition, forKey: Self.key)
    }

    func revealTitle(
        _ layer: CALayer, iconOffset: CGFloat, neighbor: CGRect, neighborOffset: CGFloat, start: CFTimeInterval
    ) {
        slide(layer, from: layer.position.x + iconOffset, start: start, key: Self.titleSlideKey)
        let title = layer.frame
        let endGap: CGFloat
        let startGap: CGFloat
        if neighbor.midX > title.midX {
            endGap = neighbor.minX - title.maxX
            startGap = endGap + neighborOffset - iconOffset
        } else {
            endGap = title.minX - neighbor.maxX
            startGap = endGap + iconOffset - neighborOffset
        }
        // Both icons and the title travel on the same curve. Keep the title
        // transparent until the space between the moving edges is wide enough.
        let revealAt = max(Self.stretchedAt, Self.clearanceTime(from: startGap, to: endGap))
        let opaqueAt = max(0.94, revealAt + (1 - revealAt) * 0.75)
        let fade = CAKeyframeAnimation(keyPath: "opacity")
        fade.values = [0, 0, 1, 1]
        fade.keyTimes = [0, NSNumber(value: revealAt), NSNumber(value: opaqueAt), 1]
        fade.timingFunctions = [
            CAMediaTimingFunction(name: .linear),
            CAMediaTimingFunction(name: .easeIn),
            CAMediaTimingFunction(name: .linear),
        ]
        fade.duration = Self.duration
        fade.beginTime = layer.convertTime(start, from: nil)
        fade.fillMode = .backwards
        layer.add(fade, forKey: Self.key)
    }

    private static func clearanceTime(from startGap: CGFloat, to endGap: CGFloat) -> Double {
        guard startGap < titleClearance, endGap > startGap else { return 0 }
        let travelFraction = min(1, Double((titleClearance - startGap) / (endGap - startGap)))
        // Invert the y component of the slide's cubic Bézier, then use x
        // to convert the required travel fraction to elapsed time.
        var lower = 0.0
        var upper = 1.0
        for _ in 0..<24 {
            let t = (lower + upper) / 2
            if t * t * (3 - 2 * t) < travelFraction {
                lower = t
            } else {
                upper = t
            }
        }
        let t = upper
        let inverse = 1 - t
        return 3 * inverse * inverse * t * Double(firstSlideControlX)
            + 3 * inverse * t * t * Double(secondSlideControlX) + t * t * t
    }

    func slide(_ layer: CALayer, from previous: CGFloat, start: CFTimeInterval, key: String = Self.key) {
        guard previous != layer.position.x else { return }
        let animation = CABasicAnimation(keyPath: "position.x")
        animation.fromValue = previous
        animation.toValue = layer.position.x
        animation.timingFunction = CAMediaTimingFunction(
            controlPoints: Self.firstSlideControlX, 0, Self.secondSlideControlX, 1
        )
        animation.duration = Self.duration
        animation.beginTime = layer.convertTime(start, from: nil)
        animation.fillMode = .backwards
        layer.add(animation, forKey: key)
    }

    private func keyframes(_ property: String, values: [CGFloat]) -> CAKeyframeAnimation {
        let animation = CAKeyframeAnimation(keyPath: property)
        animation.values = values
        animation.keyTimes = [0, NSNumber(value: Self.stretchedAt), 0.78, 1]
        animation.timingFunctions = [
            CAMediaTimingFunction(name: .easeOut),
            CAMediaTimingFunction(name: .easeInEaseOut),
            CAMediaTimingFunction(name: .easeOut),
        ]
        animation.duration = Self.duration
        return animation
    }
}

private final class BlizzardNativeTabButton: UIButton {
    private static let iconSize: CGFloat = 18
    private static let spacing: CGFloat = 8
    private static let horizontalPadding: CGFloat = 9

    private let icon = UIImageView()
    private let darkIcon = UIImageView()
    private let ink = UIView()
    private let inkMask = CALayer()
    private let label = UILabel()
    private var rightToLeft = false

    var preferredWidth: CGFloat {
        ceil(label.intrinsicContentSize.width) + Self.iconSize + Self.spacing + 2 * Self.horizontalPadding
    }

    var visibleIconCenterX: CGFloat {
        if let layer = icon.layer.presentation(), let dock = layer.superlayer?.superlayer {
            return layer.convert(CGPoint(x: layer.bounds.midX, y: layer.bounds.midY), to: dock).x
        }
        return frame.minX + icon.center.x
    }

    init(symbol: String) {
        super.init(frame: .zero)
        isAccessibilityElement = true
        let image = UIImage(systemName: symbol, withConfiguration: UIImage.SymbolConfiguration(weight: .medium))
        for imageView in [icon, darkIcon] {
            imageView.image = image
            imageView.contentMode = .scaleAspectFit
            imageView.isAccessibilityElement = false
        }
        icon.tintColor = BlizzardNativePalette.primary
        addSubview(icon)

        // Dark ink is drawn only where the same moving capsule covers this button.
        ink.isUserInteractionEnabled = false
        ink.accessibilityElementsHidden = true
        inkMask.backgroundColor = UIColor.black.cgColor
        ink.layer.mask = inkMask
        darkIcon.tintColor = BlizzardNativePalette.background
        ink.addSubview(darkIcon)
        label.lineBreakMode = .byTruncatingTail
        label.textColor = BlizzardNativePalette.background
        ink.addSubview(label)
        addSubview(ink)
    }

    required init?(coder: NSCoder) { return nil }

    private var hasConfiguredFont = false

    func update(title: String, fontSize: CGFloat, selected: Bool, rightToLeft: Bool) {
        if label.text != title {
            label.text = title
            accessibilityLabel = title
        }
        if label.font.pointSize != fontSize || !hasConfiguredFont {
            label.font = .systemFont(ofSize: fontSize, weight: .medium)
            hasConfiguredFont = true
        }
        self.rightToLeft = rightToLeft
        isSelected = selected
        accessibilityTraits = selected ? [.button, .selected] : .button
        label.isHidden = !selected
    }

    func alignInk(with capsule: CGRect) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        inkMask.frame = capsule.offsetBy(dx: -frame.minX, dy: -frame.minY)
        inkMask.cornerRadius = capsule.height / 2
        CATransaction.commit()
    }

    func animateInk(_ motion: BlizzardNativeDockMotion, fromIconCenter: CGFloat, start: CFTimeInterval) {
        motion.animate(inkMask, start: start, originX: frame.minX)
        let startingIconX = fromIconCenter - frame.minX
        motion.slide(icon.layer, from: startingIconX, start: start)
        motion.slide(darkIcon.layer, from: startingIconX, start: start)
    }

    func revealTitle(
        _ motion: BlizzardNativeDockMotion, fromIconCenter: CGFloat, beside neighbor: BlizzardNativeTabButton,
        fromNeighborCenter: CGFloat, start: CFTimeInterval
    ) {
        let neighborIcon = neighbor.icon.frame.offsetBy(dx: neighbor.frame.minX - frame.minX, dy: 0)
        motion.revealTitle(
            label.layer, iconOffset: fromIconCenter - (frame.minX + icon.center.x),
            neighbor: neighborIcon, neighborOffset: fromNeighborCenter - (neighbor.frame.minX + neighbor.icon.center.x),
            start: start
        )
    }

    func stopMotion() {
        inkMask.removeAnimation(forKey: BlizzardNativeDockMotion.key)
        icon.layer.removeAnimation(forKey: BlizzardNativeDockMotion.key)
        darkIcon.layer.removeAnimation(forKey: BlizzardNativeDockMotion.key)
        label.layer.removeAnimation(forKey: BlizzardNativeDockMotion.key)
        label.layer.removeAnimation(forKey: BlizzardNativeDockMotion.titleSlideKey)
    }

    override var isHighlighted: Bool {
        didSet { alpha = isHighlighted ? 0.78 : 1 }
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        ink.frame = bounds
        let titleWidth = isSelected
            ? min(max(0, bounds.width - Self.iconSize - Self.spacing - 2 * Self.horizontalPadding),
                  ceil(label.intrinsicContentSize.width))
            : 0
        let groupWidth = Self.iconSize + (isSelected ? Self.spacing + titleWidth : 0)
        let groupX = (bounds.width - groupWidth) / 2
        let iconX = rightToLeft ? groupX + groupWidth - Self.iconSize : groupX
        let titleX = rightToLeft ? groupX : iconX + Self.iconSize + Self.spacing
        icon.frame = CGRect(
            x: iconX, y: (bounds.height - Self.iconSize) / 2, width: Self.iconSize, height: Self.iconSize
        )
        darkIcon.frame = icon.frame
        label.frame = CGRect(x: titleX, y: 0, width: titleWidth, height: bounds.height)
    }
}

struct BlizzardNativeTabBarState {
    static let defaultFontSize: CGFloat = 13

    let titles: [String]
    let selectedIndex: Int
    let tintColor: UIColor
    let dark: Bool
    let fontSize: CGFloat
    let reduceMotion: Bool
    let rightToLeft: Bool

    init?(arguments: Any?) {
        guard
            let values = arguments as? [String: Any],
            let titles = values["titles"] as? [String],
            titles.count == 2,
            let selectedIndex = Self.integer(values["selectedIndex"]),
            titles.indices.contains(selectedIndex),
            let argb = Self.argb(values["tint"]),
            let darkNumber = values["dark"] as? NSNumber,
            CFGetTypeID(darkNumber) == CFBooleanGetTypeID()
        else { return nil }

        self.titles = titles
        self.selectedIndex = selectedIndex
        tintColor = UIColor(
            red: CGFloat((argb >> 16) & 0xFF) / 255,
            green: CGFloat((argb >> 8) & 0xFF) / 255,
            blue: CGFloat(argb & 0xFF) / 255,
            alpha: CGFloat((argb >> 24) & 0xFF) / 255
        )
        dark = darkNumber.boolValue
        let size = (values["fontSize"] as? NSNumber)?.doubleValue ?? Double(Self.defaultFontSize)
        guard size.isFinite, size > 0 else { return nil }
        fontSize = CGFloat(size)
        reduceMotion = values["reduceMotion"] as? Bool ?? false
        rightToLeft = values["rightToLeft"] as? Bool ?? false
    }

    private init(titles: [String], selectedIndex: Int, tintColor: UIColor, dark: Bool) {
        self.titles = titles
        self.selectedIndex = selectedIndex
        self.tintColor = tintColor
        self.dark = dark
        fontSize = Self.defaultFontSize
        reduceMotion = false
        rightToLeft = false
    }

    static let fallback = BlizzardNativeTabBarState(
        titles: ["Home", "Settings"],
        selectedIndex: 0,
        tintColor: BlizzardNativePalette.accent,
        dark: true
    )

    private static func integer(_ value: Any?) -> Int? {
        guard
            let number = value as? NSNumber,
            CFGetTypeID(number) != CFBooleanGetTypeID(),
            number.doubleValue.isFinite,
            number.doubleValue.rounded(.towardZero) == number.doubleValue,
            number.doubleValue >= Double(Int.min),
            number.doubleValue <= Double(Int.max)
        else { return nil }
        return number.intValue
    }

    private static func argb(_ value: Any?) -> UInt32? {
        guard
            let number = value as? NSNumber,
            CFGetTypeID(number) != CFBooleanGetTypeID(),
            number.doubleValue.isFinite,
            number.doubleValue.rounded(.towardZero) == number.doubleValue,
            number.doubleValue >= 0,
            number.doubleValue <= Double(UInt32.max)
        else { return nil }
        return number.uint32Value
    }
}

final class BlizzardEnvironmentChannel: NSObject, FlutterStreamHandler {
    private var observers: [NSObjectProtocol] = []

    static func register(with registrar: FlutterPluginRegistrar) {
        let methods = FlutterMethodChannel(name: "app.blizzard/environment", binaryMessenger: registrar.messenger())
        methods.setMethodCallHandler { call, result in
            if call.method == "current" {
                result(currentSettings())
            } else {
                result(FlutterMethodNotImplemented)
            }
        }
        let changes = FlutterEventChannel(name: "app.blizzard/environment/changes", binaryMessenger: registrar.messenger())
        changes.setStreamHandler(BlizzardEnvironmentChannel())
    }

    private static func currentSettings() -> [String: Bool] {
        [
            "reduceTransparency": UIAccessibility.isReduceTransparencyEnabled,
            "lowPowerMode": ProcessInfo.processInfo.isLowPowerModeEnabled,
        ]
    }

    func onListen(withArguments arguments: Any?, eventSink events: @escaping FlutterEventSink) -> FlutterError? {
        stopObserving()
        observers = [
            UIAccessibility.reduceTransparencyStatusDidChangeNotification,
            Notification.Name.NSProcessInfoPowerStateDidChange,
        ].map { name in
            NotificationCenter.default.addObserver(forName: name, object: nil, queue: .main) { _ in
                events(Self.currentSettings())
            }
        }
        events(Self.currentSettings())
        return nil
    }

    func onCancel(withArguments arguments: Any?) -> FlutterError? {
        stopObserving()
        return nil
    }

    private func stopObserving() {
        for observer in observers {
            NotificationCenter.default.removeObserver(observer)
        }
        observers.removeAll()
    }

    deinit { stopObserving() }
}
