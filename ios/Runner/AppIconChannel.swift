import Flutter
import UIKit

enum AppIcon: String, CaseIterable {
    case classic
    case azimuth
    case moon
    case tunnel

    var alternateName: String? {
        switch self {
        case .classic: return nil
        case .azimuth: return "AppIconAzimuth"
        case .moon: return "AppIconMoon"
        case .tunnel: return "AppIconTunnel"
        }
    }
}

@MainActor
protocol AppIconApplication {
    var alternateIconName: String? { get }
    var supportsAlternateIcons: Bool { get }
    func changeIcon(to name: String?, completion: @escaping (Error?) -> Void)
}

extension UIApplication: AppIconApplication {
    func changeIcon(to name: String?, completion: @escaping (Error?) -> Void) {
        setAlternateIconName(name, completionHandler: completion)
    }
}

final class AppIconChannel {
    private let injectedApplication: AppIconApplication?
    @MainActor private var isChangingIcon = false

    init(application: AppIconApplication? = nil) {
        injectedApplication = application
    }

    static func register(with registrar: FlutterPluginRegistrar) {
        let channel = FlutterMethodChannel(name: "luma/app_icon", binaryMessenger: registrar.messenger())
        let handler = AppIconChannel()
        channel.setMethodCallHandler { call, result in
            DispatchQueue.main.async {
                handler.handle(call, result: result)
            }
        }
    }

    @MainActor private var application: AppIconApplication {
        injectedApplication ?? UIApplication.shared
    }

    @MainActor var currentIcon: AppIcon {
        let name = application.alternateIconName
        return AppIcon.allCases.first { $0.alternateName == name } ?? .classic
    }

    @MainActor private func handle(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
        switch call.method {
        case "getIcon":
            result(currentIcon.rawValue)
        case "supportsAlternateIcons":
            result(application.supportsAlternateIcons)
        case "setIcon":
            guard let argument = call.arguments as? String, let icon = AppIcon(rawValue: argument) else {
                result(FlutterError(code: "bad_args", message: nil, details: nil))
                return
            }
            setIcon(icon) { result($0) }
        default:
            result(FlutterMethodNotImplemented)
        }
    }

    @MainActor func setIcon(_ icon: AppIcon, result: @escaping (String) -> Void) {
        guard application.supportsAlternateIcons, !isChangingIcon,
              application.alternateIconName != icon.alternateName else {
            result(currentIcon.rawValue)
            return
        }

        isChangingIcon = true
        application.changeIcon(to: icon.alternateName) { _ in
            // UIKit may complete off-main. Read back the system's choice even on failure or cancellation.
            DispatchQueue.main.async {
                self.isChangingIcon = false
                result(self.currentIcon.rawValue)
            }
        }
    }
}
