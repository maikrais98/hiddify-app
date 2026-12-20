//
//  MethodHandler.swift
//  Runner
//
//  Created by GFWFighter on 10/23/23.
//

import Flutter
import Combine
import HiddifyCore

public class MethodHandler: NSObject, FlutterPlugin {
    
    private var cancelBag: Set<AnyCancellable> = []
    
    public static let name = "\(Bundle.main.serviceIdentifier)/method"
    
    public static func register(with registrar: FlutterPluginRegistrar) {
        let channel = FlutterMethodChannel(name: Self.name, binaryMessenger: registrar.messenger())
        let instance = MethodHandler()
        registrar.addMethodCallDelegate(instance, channel: channel)
        instance.channel = channel
    }
    
    private var channel: FlutterMethodChannel?
    
    public func handle(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
        @Sendable func mainResult(_ res: Any?) async -> Void {
            await MainActor.run {
                result(res)
            }
        }
        
        switch call.method {
        case "get_grpc_server_public_key":
            // Flutter calls handlers on the main thread; a call into the core never runs there
            DispatchQueue.global(qos: .userInitiated).async {
                let key = HiddifyCore.getServerPublicKey()
                DispatchQueue.main.async { result(FlutterStandardTypedData(bytes: key)) }
            }
        case "change_hiddify_options":
            guard let options = call.arguments as? String else {
                result(FlutterError(code: "INVALID_ARGS", message: nil, details: nil))
                return
            }
            VPNConfig.shared.configOptions = options
            result(true)
        case "setup":
                Task {
                    guard
                        let args = call.arguments as? [String: Any?],
                        let baseDir = args["baseDir"] as? String,
                        let workingDir = args["workingDir"] as? String,
                        let tempDir = args["tempDir"] as? String,
                        let mode = args["mode"] as? Int,
                        let grpcPort = args["grpcPort"] as? Int
                    else {
                        result(FlutterError(code: "INVALID_ARGS", message: nil, details: nil))
                        return
                    }
                    VPNConfig.shared.baseDir=baseDir
                    VPNConfig.shared.workingDir=workingDir
                    VPNConfig.shared.tempDir=tempDir
                    let opts = SetupOptions(
                        basePath: baseDir,
                        workingDir: workingDir,
                        tempDir: tempDir,
                        listen: "127.0.0.1:\(grpcPort)",
                        secret: "",
                        debug: false,
                        mode: Int32(mode), // 1 = mTLS, 3/4 = insecure
                        fixAndroidStack: false,
                        memoryLimit: 0,
                        lowMemory: false,
                        appVersion: "",
                        appMarketingVersion: ""
                    )
                    do {
                        try HiddifyCore.setup(opts)
                    } catch {
                        await mainResult(FlutterError(code: "SETUP", message: error.localizedDescription, details: nil))
                        return
                    }
                    await mainResult(readVpnStatus(readID: args["vpnStatusReadID"] as? String))
                }
        case "vpn_connected_since":
            Task { @MainActor in
                result(VPNManager.shared.connectedSinceMilliseconds)
            }
        case "setup_vpn":
            // Reload NE preferences and publish the live tunnel status (app relaunch / resume).
            let args = call.arguments as? [String: Any]
            Task {
                await mainResult(readVpnStatus(readID: args?["vpnStatusReadID"] as? String))
            }
        case "start":
            Task {
                guard
                    let args = call.arguments as? [String:Any?],
                    let path = args["path"] as? String,
                    let name = args["name"] as? String,
                    let grpcPort=args["grpcPort"] as? Int
                else {
                    await mainResult(FlutterError(code: "INVALID_ARGS", message: nil, details: nil))
                    return
                }
                VPNConfig.shared.activeConfigPath = path
                VPNConfig.shared.activeProfileName = name
                VPNConfig.shared.grpcServiceModePort=grpcPort
                
                do {
                    try await VPNManager.shared.connect(
                        with: path,
                        grpcServiceModePort: grpcPort,
                        disableMemoryLimit: VPNConfig.shared.disableMemoryLimit
                    )
                } catch {
                    await mainResult(vpnError("SETUP_CONNECTION", error))
                    return
                }
                await mainResult(true)
            }
//        case "restart":
//            Task { [unowned self] in
//                guard
//                    let args = call.arguments as? [String:Any?],
//                    let path = args["path"] as? String,
//                    let name = args["name"] as? String,
//                    let grpcPort=args["grpcPort"] as? Int
//                else {
//                    await mainResult(FlutterError(code: "INVALID_ARGS", message: nil, details: nil))
//                    return
//                }
//                VPNConfig.shared.activeConfigPath = path
//                VPNConfig.shared.activeProfileName = name
//                VPNConfig.shared.grpcServiceModePort=grpcPort
//                
//                
//                VPNManager.shared.disconnect()
//                await waitForStop().value
//                var error: NSError?
//                do {
//                    try await VPNManager.shared.setup()
//                    try await VPNManager.shared.connect(with: path, disableMemoryLimit: VPNConfig.shared.disableMemoryLimit)
//                } catch {
//                    await mainResult(FlutterError(code: "SETUP_CONNECTION", message: error.localizedDescription, details: nil))
//                    return
//                }
//                await mainResult(true)
//            }
        case "stop":
            Task {
                do {
                    try await VPNManager.shared.disconnect()
                    await mainResult(true)
                } catch {
                    await mainResult(vpnError("STOP_CONNECTION", error))
                }
            }
        case "set_kill_switch":
            let args = call.arguments as? [String: Any]
            Task {
                do {
                    try await VPNManager.shared.setKillSwitch(
                        on: args?["on"] as? Bool ?? false,
                        allowLan: args?["allowLan"] as? Bool ?? true
                    )
                    await mainResult(true)
                } catch {
                    await mainResult(vpnError("SET_KILL_SWITCH", error))
                }
            }
        case "set_always_on":
            guard let on = call.arguments as? Bool else {
                result(FlutterError(code: "INVALID_ARGS", message: nil, details: nil))
                return
            }
            Task {
                do {
                    try await VPNManager.shared.setAlwaysOn(on)
                    await mainResult(true)
                } catch {
                    await mainResult(vpnError("SET_ALWAYS_ON", error))
                }
            }
        case "reset":
            Task {
                do {
                    try await VPNManager.shared.reset()
                    await mainResult(true)
                } catch {
                    await mainResult(vpnError("RESET_VPN", error))
                }
            }
        default:
            result(FlutterMethodNotImplemented)
        }
    }

    @MainActor private func readVpnStatus(readID: String?) async -> [String: String] {
        do {
            return try await VPNManager.shared.setup(readID: readID)
        } catch {
            return [
                "status": "VpnStatusUnavailable",
                "message": (error as? VPNManagerFailure)?.message ?? "VPN load failed",
            ]
        }
    }

    private func vpnError(_ code: String, _ error: Error) -> FlutterError {
        FlutterError(code: code, message: (error as? VPNManagerFailure)?.message, details: nil)
    }
    
    private func waitForStop() -> Future<Void, Never> {
        return Future { promise in
            var cancellable: AnyCancellable? = nil
            cancellable = VPNManager.shared.$statusUpdate
                .filter { $0.status == .disconnected }
                .first()
                .delay(for: 0.5, scheduler: RunLoop.current)
                .sink(receiveValue: { _ in
                    promise(.success(()))
                    cancellable?.cancel()
                })
        }
    }
}
