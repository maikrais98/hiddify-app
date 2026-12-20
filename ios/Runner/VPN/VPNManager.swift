//
//  VPNManager.swift
//  Runner
//
//  Created by GFWFighter on 7/25/1402 AP.
//

import Foundation
import Combine
import NetworkExtension

enum VPNManagerAlertType: String {
    case RequestVPNPermission
    case RequestNotificationPermission
    case EmptyConfiguration
    case StartCommandServer
    case CreateService
    case StartService
}

struct VPNManagerAlert {
    let alert: VPNManagerAlertType?
    let message: String?
}

struct VPNManagerFailure: Error {
    enum Stage: String {
        case load, save, start, stop, reset
    }

    let stage: Stage
    let nativeError: NSError?

    init(_ stage: Stage, underlying: Error? = nil) {
        self.stage = stage
        self.nativeError = underlying.map { $0 as NSError }
    }

    var message: String {
        if let nativeError, nativeError.domain == NEVPNErrorDomain {
            return "VPN \(stage.rawValue) failed (NEVPNError \(nativeError.code))"
        }
        return "VPN \(stage.rawValue) failed"
    }
}

struct VPNStatusUpdate: Equatable {
    let status: NEVPNStatus
    let readID: String?

    var payload: [String: String] {
        var data = VPNManager.statusPayload(for: status)
        data["vpnStatusReadID"] = readID
        return data
    }
}

class VPNManager: ObservableObject {
    private var observer: NSObjectProtocol?
    @MainActor private var manager: NETunnelProviderManager?
    @MainActor private var pendingPreferenceOperation: Task<Void, Never>?
    private let providerIdentifier: String?
    private let defaults: UserDefaults
    private let loadManagers: () async throws -> [NETunnelProviderManager]
    private var timer: Timer?
            
    static let shared: VPNManager = VPNManager()
        
    @Published private(set) var statusUpdate = VPNStatusUpdate(status: .invalid, readID: nil)
    var state: NEVPNStatus { statusUpdate.status }
    @Published private(set) var alert: VPNManagerAlert = .init(alert: nil, message: nil)
    
    @Published private(set) var upload: Int64 = 0
    @Published private(set) var download: Int64 = 0
    @Published private(set) var elapsedTime: TimeInterval = 0
    
    private var _connectTime: Date?
    private var connectTime: Date? {
        set {
            UserDefaults(suiteName: FilePath.groupName)?.set(newValue?.timeIntervalSince1970, forKey: "SingBoxConnectTime")
            _connectTime = newValue
        }
        get {
            if let _connectTime {
                return _connectTime
            }
            guard let interval = UserDefaults(suiteName: FilePath.groupName)?.value(forKey: "SingBoxConnectTime") as? TimeInterval else {
                return nil
            }
            return Date(timeIntervalSince1970: interval)
        }
    }
    private var readingWS: Bool = false
    
    @Published var isConnectedToAnyVPN: Bool = false
    
    init(
        providerIdentifier: String? = (Bundle.main.object(forInfoDictionaryKey: "BASE_BUNDLE_IDENTIFIER") as? String)
            .flatMap { $0.isEmpty ? nil : $0 + ".HiddifyPacketTunnel" },
        defaults: UserDefaults = .standard,
        loadManagers: @escaping () async throws -> [NETunnelProviderManager] = {
            let managers: [NETunnelProviderManager]? = try await NETunnelProviderManager.loadAllFromPreferences()
            return managers ?? []
        }
    ) {
        self.providerIdentifier = providerIdentifier
        self.defaults = defaults
        self.loadManagers = loadManagers
        observer = NotificationCenter.default.addObserver(forName: .NEVPNStatusDidChange, object: nil, queue: nil) {
            [weak self] notification in
            guard let connection = notification.object as? NEVPNConnection else { return }
            Task { @MainActor [weak self] in
                guard let self, let manager, owns(manager), connection === manager.connection else { return }
                setState(connection.status)
            }
        }

        timer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self else { return }
                updateStats()
                elapsedTime = -1 * (connectTime?.timeIntervalSinceNow ?? 0)
            }
        }
    }

    deinit {
        if let observer {
            NotificationCenter.default.removeObserver(observer)
        }
        timer?.invalidate()
    }

    // Preference calls suspend while talking to iOS. Keep each load, policy and session operation
    // together so a different channel call cannot replace its selected profile while it is waiting.
    @MainActor private func serialize<Value>(_ operation: @escaping @MainActor () async throws -> Value) async throws -> Value {
        let previous = pendingPreferenceOperation
        let next = Task {
            await previous?.value
            return try await operation()
        }
        pendingPreferenceOperation = Task { _ = await next.result }
        return try await next.value
    }

    private static func belongs(_ manager: NETunnelProviderManager, to providerIdentifier: String) -> Bool {
        (manager.protocolConfiguration as? NETunnelProviderProtocol)?.providerBundleIdentifier == providerIdentifier
    }

    private func owns(_ manager: NETunnelProviderManager) -> Bool {
        guard let providerIdentifier else { return false }
        return Self.belongs(manager, to: providerIdentifier)
    }

    static func preferredManager(
        _ managers: [NETunnelProviderManager],
        providerIdentifier: String,
        status: (NETunnelProviderManager) -> NEVPNStatus = { $0.connection.status }
    ) -> NETunnelProviderManager? {
        func priority(_ manager: NETunnelProviderManager) -> Int {
            switch status(manager) {
            case .connected, .reasserting: return 3
            case .connecting: return 2
            case .disconnecting: return 1
            default: return manager.isEnabled ? 0 : -1
            }
        }
        return managers
            .filter { belongs($0, to: providerIdentifier) }
            .max { priority($0) < priority($1) }
    }

    private func savedManagers() async throws -> [NETunnelProviderManager] {
        guard providerIdentifier != nil else { throw VPNManagerFailure(.load) }
        do {
            return try await loadManagers()
        } catch {
            throw VPNManagerFailure(.load, underlying: error)
        }
    }

    @MainActor var connectedSinceMilliseconds: Int64? {
        guard let manager, owns(manager), manager.connection.status == .connected,
              let start = manager.connection.connectedDate else { return nil }
        return Int64(start.timeIntervalSince1970 * 1000)
    }

    @MainActor func setup(readID: String? = nil) async throws -> [String: String] {
        try await serialize { [self] in
            _ = try await loadSelectedManager(readID: readID)
            return statusUpdate.payload
        }
    }

    @MainActor private func loadSelectedManager(readID: String? = nil) async throws -> NETunnelProviderManager? {
        guard let providerIdentifier else { throw VPNManagerFailure(.load) }
        let selected = Self.preferredManager(try await savedManagers(), providerIdentifier: providerIdentifier)
        manager = selected
        setState(selected?.connection.status ?? .disconnected, readID: readID)
        return selected
    }

    @MainActor private func setState(_ status: NEVPNStatus, readID: String? = nil) {
        let next = VPNStatusUpdate(status: status, readID: readID ?? statusUpdate.readID)
        if statusUpdate != next { statusUpdate = next }
    }

    @MainActor private func newManager() throws -> NETunnelProviderManager {
        guard let providerIdentifier else { throw VPNManagerFailure(.load) }
        let manager = NETunnelProviderManager()
        let configuration = NETunnelProviderProtocol()
        configuration.providerBundleIdentifier = providerIdentifier
        configuration.serverAddress = "localhost"
        manager.protocolConfiguration = configuration
        manager.localizedDescription = Bundle.main.object(forInfoDictionaryKey: "CFBundleDisplayName") as? String ?? "Luma"
        return manager
    }

    @MainActor private func save(_ manager: NETunnelProviderManager) async throws {
        guard owns(manager) else { throw VPNManagerFailure(.save) }
        do {
            try await manager.saveToPreferences()
        } catch {
            throw VPNManagerFailure(.save, underlying: error)
        }
    }

    @MainActor private func reload(_ manager: NETunnelProviderManager) async throws {
        do {
            try await manager.loadFromPreferences()
        } catch {
            throw VPNManagerFailure(.load, underlying: error)
        }
        guard owns(manager) else { throw VPNManagerFailure(.load) }
    }

    /// The saved iOS profile and Flutter options must agree before the tunnel starts.
    private func applyKillSwitch(_ manager: NETunnelProviderManager, on: Bool, allowLan: Bool) throws {
        guard let configuration = manager.protocolConfiguration as? NETunnelProviderProtocol,
              let providerIdentifier, configuration.providerBundleIdentifier == providerIdentifier
        else { throw VPNManagerFailure(.save) }
        configuration.includeAllNetworks = on
        configuration.excludeLocalNetworks = on && allowLan
        manager.protocolConfiguration = configuration
    }

    @MainActor func setKillSwitch(on: Bool, allowLan: Bool) async throws {
        try await serialize { [self] in
            if let manager = try await loadSelectedManager() {
                try applyKillSwitch(manager, on: on, allowLan: allowLan)
                try await save(manager)
            }
            // A start queued behind this save must see the same policy even before Flutter
            // refreshes its preferences cache.
            defaults.set(on, forKey: "flutter.kill-switch")
            defaults.set(allowLan, forKey: "flutter.kill-switch-allow-lan")
        }
    }

    private func applyOnDemand(_ on: Bool, to manager: NETunnelProviderManager) {
        if on {
            let rule = NEOnDemandRuleConnect()
            rule.interfaceTypeMatch = .any
            rule.probeURL = URL(string: "http://captive.apple.com")
            manager.onDemandRules = [rule]
        } else {
            manager.onDemandRules = []
        }
        manager.isOnDemandEnabled = on
    }

    @MainActor func setAlwaysOn(_ on: Bool) async throws {
        try await serialize { [self] in
            // Turning it on while disconnected waits for the user's next connect.
            if let manager = try await loadSelectedManager(), manager.isOnDemandEnabled != on {
                let status = manager.connection.status
                if !on || status == .connected || status == .connecting || status == .reasserting {
                    applyOnDemand(on, to: manager)
                    try await save(manager)
                }
            }
            VPNConfig.shared.alwaysOn = on
        }
    }

    @MainActor private func set(upload: Int64, download: Int64) {
        self.upload = upload
        self.download = download
    }
    
    var isAnyVPNConnected: Bool {
        guard let cfDict = CFNetworkCopySystemProxySettings() else { return false }
        let nsDict = cfDict.takeRetainedValue() as NSDictionary
        guard let keys = nsDict["__SCOPED__"] as? NSDictionary else {
            return false
        }
        for key: String in keys.allKeys as! [String] {
            if key == "tap" || key == "tun" || key == "ppp" || key == "ipsec" || key == "ipsec0" {
                return true
            } else if key.starts(with: "utun") {
                return true
            }
        }
        return false
    }
    
    @MainActor func reset() async throws {
        try await serialize { [self] in
            let managers = try await savedManagers().filter(owns)
            for manager in managers {
                try await stop(manager)
            }
            for manager in managers {
                guard owns(manager) else { throw VPNManagerFailure(.reset) }
                do {
                    try await manager.removeFromPreferences()
                } catch {
                    throw VPNManagerFailure(.reset, underlying: error)
                }
                if self.manager === manager { self.manager = nil }
            }
            if try await loadSelectedManager() == nil {
                let manager = try newManager()
                try await save(manager)
                try await reload(manager)
                self.manager = manager
                setState(manager.connection.status)
            }
        }
    }

    @MainActor private func updateStats() {
        let isAnyVPNConnected = self.isAnyVPNConnected
        if isConnectedToAnyVPN != isAnyVPNConnected {
            isConnectedToAnyVPN = isAnyVPNConnected
        }
        guard state == .connected, let manager, owns(manager),
              let connection = manager.connection as? NETunnelProviderSession
        else { return }
        do {
            try connection.sendProviderMessage("stats".data(using: .utf8)!) { [weak self] response in
                guard
                    let response,
                    let response = String(data: response, encoding: .utf8)
                else { return }
                let responseComponents = response.components(separatedBy: ",")
                guard
                    responseComponents.count == 2,
                    let upload = Int64(responseComponents[0]),
                    let download = Int64(responseComponents[1])
                else { return }
                Task { @MainActor [weak self] in
                    guard let self, let manager = self.manager, owns(manager),
                          connection === manager.connection
                    else { return }
                    set(upload: upload, download: download)
                }
            }
        } catch {
            print(error.localizedDescription)
        }
    }
    
    @MainActor func connect(
        with config: String,
        grpcServiceModePort: Int,
        disableMemoryLimit: Bool = false
    ) async throws {
        try await serialize { [self] in
            let manager = try await loadSelectedManager() ?? newManager()
            guard manager.connection.status == .disconnected || manager.connection.status == .invalid else {
                throw VPNManagerFailure(.start)
            }
            manager.isEnabled = true
            let alwaysOn = VPNConfig.shared.alwaysOn
            if !alwaysOn { applyOnDemand(false, to: manager) }
            try applyKillSwitch(
                manager,
                on: defaults.object(forKey: "flutter.kill-switch") as? Bool ?? false,
                allowLan: defaults.object(forKey: "flutter.kill-switch-allow-lan") as? Bool ?? true
            )
            try await save(manager)
            try await reload(manager)
            self.manager = manager
            setState(manager.connection.status)

            let options: [String: NSObject] = [
                "Config": config as NSString,
                "GrpcServiceModePort": NSNumber(value: grpcServiceModePort),
                "DisableMemoryLimit": (disableMemoryLimit ? "YES" : "NO") as NSString,
            ]
            do {
                try manager.connection.startVPNTunnel(options: options)
            } catch {
                throw VPNManagerFailure(.start, underlying: error)
            }
            // Saving a new On-Demand rule can launch the tunnel itself. Arm it only after
            // the explicit start was accepted, so a failed load or start leaves it off.
            if alwaysOn && !manager.isOnDemandEnabled {
                applyOnDemand(true, to: manager)
                do {
                    try await save(manager)
                } catch {
                    applyOnDemand(false, to: manager)
                    if owns(manager) { manager.connection.stopVPNTunnel() }
                    throw error
                }
            }
            set(upload: 0, download: 0)
            connectTime = .now
        }
    }

    @MainActor func disconnect() async throws {
        try await serialize { [self] in
            guard let manager = try await loadSelectedManager() else { return }
            try await stop(manager)
        }
    }

    @MainActor private func stop(_ manager: NETunnelProviderManager) async throws {
        guard owns(manager) else { throw VPNManagerFailure(.stop) }
        if manager.isOnDemandEnabled {
            applyOnDemand(false, to: manager)
            do {
                try await save(manager)
            } catch {
                // Still honor the stop request if the policy could not be saved.
                if owns(manager) { manager.connection.stopVPNTunnel() }
                throw error
            }
        }
        let connection = manager.connection
        let timeout: TimeInterval = 5
        let deadline = ProcessInfo.processInfo.systemUptime + timeout
        if connection.status != .disconnected && connection.status != .invalid {
            connection.stopVPNTunnel()
        }
        // iOS accepts the stop request before the session stops. Keep an overlapping start/reset
        // from using the profile while it is still stopping.
        while connection.status != .disconnected && connection.status != .invalid {
            guard ProcessInfo.processInfo.systemUptime < deadline else { throw VPNManagerFailure(.stop) }
            try await Task.sleep(nanoseconds: 100_000_000)
        }
        if connection === self.manager?.connection { setState(connection.status) }
    }

    /// Status map matching StatusEventHandler / Dart `CoreStatus.fromEvent`.
    static func statusPayload(for status: NEVPNStatus) -> [String: String] {
        switch status {
        case .reasserting, .connecting:
            return ["status": "Starting"]
        case .connected:
            return ["status": "Started"]
        case .disconnecting:
            return ["status": "Stopping"]
        case .disconnected:
            return ["status": "Stopped"]
        case .invalid:
            return ["status": "VpnStatusUnavailable"]
        @unknown default:
            return ["status": "VpnStatusUnavailable"]
        }
    }

}
