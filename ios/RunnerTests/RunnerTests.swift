import NetworkExtension
import UIKit
import XCTest
@testable import Luma

class RunnerTests: XCTestCase {
  private let ownIdentifier = "example.runner.HiddifyPacketTunnel"

  private func profile(providerIdentifier: String? = nil, isEnabled: Bool = false) -> NETunnelProviderManager {
    let profile = NETunnelProviderManager()
    let configuration = NETunnelProviderProtocol()
    configuration.providerBundleIdentifier = providerIdentifier
    profile.protocolConfiguration = configuration
    profile.isEnabled = isEnabled
    return profile
  }

  func testVPNManagerPrefersActiveOwnProfileOverForeignAndInactiveProfiles() {
    let foreign = profile(providerIdentifier: "example.other.HiddifyPacketTunnel", isEnabled: true)
    let inactive = profile(providerIdentifier: ownIdentifier, isEnabled: true)
    let stopping = profile(providerIdentifier: ownIdentifier, isEnabled: true)
    let active = profile(providerIdentifier: ownIdentifier, isEnabled: true)
    let preferred = VPNManager.preferredManager(
      [foreign, inactive, stopping, active], providerIdentifier: ownIdentifier
    ) { manager in
      if manager === active { return .reasserting }
      if manager === stopping { return .disconnecting }
      if manager === foreign { return .connected }
      return .disconnected
    }
    XCTAssertTrue(preferred === active)
  }

  func testVPNManagerIgnoresProfilesWithoutMatchingProvider() {
    let foreign = profile(providerIdentifier: "example.other.HiddifyPacketTunnel")
    let missingIdentifier = profile()
    let noConfiguration = NETunnelProviderManager()
    XCTAssertNil(VPNManager.preferredManager(
      [foreign, missingIdentifier, noConfiguration], providerIdentifier: ownIdentifier
    ))
  }

  @MainActor func testVPNManagerSetupWithNoOwnProfileReturnsStopped() async throws {
    let foreign = profile(providerIdentifier: "example.other.HiddifyPacketTunnel")
    let manager = VPNManager(providerIdentifier: ownIdentifier, loadManagers: { [foreign] })
    let result = try await manager.setup()
    XCTAssertEqual(result, ["status": "Stopped"])
  }

  func testVPNManagerDoesNotReportInvalidStatusAsStopped() {
    XCTAssertEqual(VPNManager.statusPayload(for: .invalid), ["status": "VpnStatusUnavailable"])
    XCTAssertEqual(VPNManager.statusPayload(for: .disconnected), ["status": "Stopped"])
  }

  @MainActor func testVPNManagerDoesNotProceedWhenLoadingPreferencesFails() async {
    let error = NSError(domain: NEVPNErrorDomain, code: 5, userInfo: [NSLocalizedDescriptionKey: "fixture detail"])
    let manager = VPNManager(providerIdentifier: ownIdentifier, loadManagers: { throw error })
    do {
      try await manager.connect(with: "fixture", grpcServiceModePort: 1024)
      XCTFail("Connect must fail before saving or starting a profile")
    } catch let failure as VPNManagerFailure {
      XCTAssertEqual(failure.stage, .load)
      XCTAssertEqual(failure.message, "VPN load failed (NEVPNError 5)")
    } catch {
      XCTFail("Expected a typed VPN load failure")
    }
  }

  @MainActor func testVPNManagerPublishesKillSwitchPolicyBeforeReturning() async throws {
    let suite = "luma.tests.vpn-policy.\(UUID().uuidString)"
    let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
    defer { defaults.removePersistentDomain(forName: suite) }
    let manager = VPNManager(providerIdentifier: ownIdentifier, defaults: defaults, loadManagers: { [] })

    try await manager.setKillSwitch(on: true, allowLan: false)

    XCTAssertTrue(defaults.bool(forKey: "flutter.kill-switch"))
    XCTAssertEqual(defaults.object(forKey: "flutter.kill-switch-allow-lan") as? Bool, false)
  }
}

@MainActor
final class BlizzardNativeDockTests: XCTestCase {
  func testBothDestinationsFitAndStayAccessibleAtStandardAndLargeText() throws {
    for width: CGFloat in [320, 390] {
      for fontSize: CGFloat in [13, 26] {
        for rightToLeft in [false, true] {
          let titles = rightToLeft ? ["خانه", "تنظیمات"] : ["Главная", "Настройки"]
          var taps: [Int] = []
          let host = BlizzardNativeTabBarHostView(
            frame: CGRect(x: 0, y: 0, width: width - 24, height: 56),
            arguments: state(titles, selected: 0, fontSize: fontSize, rightToLeft: rightToLeft)
          ) { taps.append($0) }
          host.layoutIfNeeded()
          let dock = host.tabBar
          let indicator = try indicator(in: dock)
          let buttons = dock.subviews.compactMap { $0 as? UIButton }.sorted { $0.tag < $1.tag }
          XCTAssertEqual(buttons.count, 2)
          guard buttons.count == 2 else { continue }
          XCTAssertEqual(dock.accessibilityElements?.count, 2)
          XCTAssertEqual(dock.frame.midX, host.bounds.midX)
          XCTAssertTrue(host.bounds.contains(dock.frame))
          XCTAssertEqual(dock.bounds.width, fontSize == 13 ? 230 : 266, accuracy: 1)

          for selectedIndex in [0, 1, 0] {
            if selectedIndex != buttons.firstIndex(where: { $0.isSelected }) {
              buttons[selectedIndex].sendActions(for: .touchUpInside)
              XCTAssertEqual(taps.last, selectedIndex)
              XCTAssertFalse(buttons[selectedIndex].isSelected, "The route still owns selection")
              XCTAssertTrue(host.apply(
                arguments: state(titles, selected: selectedIndex, fontSize: fontSize, rightToLeft: rightToLeft)
              ))
              host.layoutIfNeeded()
            }
            XCTAssertEqual(buttons[0].frame.midX > buttons[1].frame.midX, rightToLeft)
            XCTAssertFalse(buttons[0].frame.intersects(buttons[1].frame))
            for (index, button) in buttons.enumerated() {
              let selected = index == selectedIndex
              XCTAssertTrue(dock.bounds.contains(button.frame))
              XCTAssertGreaterThanOrEqual(button.bounds.width, 44)
              XCTAssertGreaterThanOrEqual(button.bounds.height, 44)
              XCTAssertTrue(dock.hitTest(button.center, with: nil) === button)
              XCTAssertTrue(button.isAccessibilityElement)
              XCTAssertTrue(button.accessibilityTraits.contains(.button))
              XCTAssertEqual(button.accessibilityTraits.contains(.selected), selected)
              XCTAssertEqual(button.accessibilityLabel, titles[index])

              let label = try title(in: button)
              let icon = try XCTUnwrap(button.subviews.compactMap { $0 as? UIImageView }.first { $0.image != nil })
              XCTAssertEqual(label.text, titles[index])
              XCTAssertEqual(label.isHidden, !selected)
              if selected {
                XCTAssertEqual(indicator.frame, button.frame)
                XCTAssertEqual(label.font.pointSize, fontSize)
                XCTAssertGreaterThanOrEqual(label.bounds.width, label.intrinsicContentSize.width)
                XCTAssertEqual(icon.frame.midX > label.frame.midX, rightToLeft)
              } else {
                XCTAssertEqual(button.bounds.width, button.bounds.height)
              }
            }
          }
          XCTAssertEqual(taps, [1, 0])
        }
      }
    }
  }

  func testOneIndicatorStretchesBothWaysAndSnapsWithReduceMotion() throws {
    try XCTSkipIf(UIAccessibility.isReduceMotionEnabled, "Turn off system Reduce Motion to test animation.")
    let titles = ["Home", "Settings"]
    let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 390, height: 844))
    let host = BlizzardNativeTabBarHostView(
      frame: CGRect(x: 12, y: 744, width: 366, height: 56),
      arguments: state(titles, selected: 0, fontSize: 26, reduceMotion: false)
    ) { _ in }
    window.addSubview(host)
    host.layoutIfNeeded()
    let dock = host.tabBar
    let indicator = try indicator(in: dock)
    let buttons = dock.subviews.compactMap { $0 as? UIButton }

    for selectedIndex in [1, 0] {
      let start = indicator.frame
      XCTAssertTrue(host.apply(arguments: state(titles, selected: selectedIndex, fontSize: 26, reduceMotion: false)))
      host.layoutIfNeeded()
      let target = try XCTUnwrap(buttons.first { $0.tag == selectedIndex })
      XCTAssertEqual(indicator.frame, target.frame)
      XCTAssertEqual(indicator.frame.midX > start.midX, selectedIndex == 1)
      let animation = try XCTUnwrap(indicator.layer.animation(forKey: "dockSelection") as? CAAnimationGroup)
      let keyframes = try XCTUnwrap(animation.animations?.compactMap { $0 as? CAKeyframeAnimation })
      let width = try XCTUnwrap(keyframes.first { $0.keyPath == "bounds.size.width" })
      let position = try XCTUnwrap(keyframes.first { $0.keyPath == "position.x" })
      let widths = try XCTUnwrap(width.values?.compactMap { ($0 as? NSNumber)?.doubleValue })
      let positions = try XCTUnwrap(position.values?.compactMap { ($0 as? NSNumber)?.doubleValue })
      XCTAssertEqual(widths.count, 4)
      XCTAssertGreaterThan(widths.max() ?? 0, Double(indicator.bounds.width))
      for button in buttons {
        let mask = try XCTUnwrap(try ink(in: button).layer.mask)
        let inkMotion = try XCTUnwrap(mask.animation(forKey: "dockSelection") as? CAAnimationGroup)
        let inkFrames = try XCTUnwrap(inkMotion.animations?.compactMap { $0 as? CAKeyframeAnimation })
        let inkWidth = try XCTUnwrap(inkFrames.first { $0.keyPath == "bounds.size.width" })
        let inkPosition = try XCTUnwrap(inkFrames.first { $0.keyPath == "position.x" })
        XCTAssertEqual(inkWidth.keyTimes, width.keyTimes)
        XCTAssertEqual(inkPosition.keyTimes, position.keyTimes)
        XCTAssertEqual(inkWidth.values?.compactMap { ($0 as? NSNumber)?.doubleValue }, widths)
        let inkPositions = try XCTUnwrap(inkPosition.values?.compactMap { ($0 as? NSNumber)?.doubleValue })
        XCTAssertEqual(inkPositions.map { $0 + Double(button.frame.minX) }, positions)
      }
      let label = try title(in: target)
      let fade = try XCTUnwrap(label.layer.animation(forKey: "dockSelection") as? CAKeyframeAnimation)
      let stretch = try XCTUnwrap(width.keyTimes?[1].doubleValue)
      let reveal = try XCTUnwrap(fade.keyTimes?[1].doubleValue)
      XCTAssertEqual(stretch, 0.32, accuracy: 0.0001)
      XCTAssertGreaterThanOrEqual(reveal, stretch)
      XCTAssertLessThan(reveal, try XCTUnwrap(fade.keyTimes?[2].doubleValue))
      // Wide labels may have to wait beyond the stretch. Sample the installed
      // animations at first reveal, using the dock as the common coordinate space.
      let neighbor = try XCTUnwrap(buttons.first { $0 !== target })
      let icon = try XCTUnwrap(neighbor.subviews.compactMap { $0 as? UIImageView }.first)
      let textX = try centerX(label, key: "dockTitlePosition", at: reveal, in: dock)
      let iconX = try centerX(icon, key: "dockSelection", at: reveal, in: dock)
      let gap = (selectedIndex == 1 ? textX - iconX : iconX - textX)
        - Double(label.bounds.width + icon.bounds.width) / 2
      XCTAssertGreaterThanOrEqual(gap, 8 - 0.01)
      if reveal > stretch {
        XCTAssertEqual(gap, 8, accuracy: 0.01, "Reveal as soon as the neighboring icon clears the title")
      }
      XCTAssertEqual(fade.values?.compactMap { ($0 as? NSNumber)?.doubleValue }, [0, 0, 1, 1])
      XCTAssertTrue(buttons.allSatisfy { $0.layer.animationKeys()?.isEmpty ?? true })
      XCTAssertTrue(dock.hitTest(target.center, with: nil) === target)

      // Start the next leg from settled geometry without waiting on the test clock.
      indicator.layer.removeAllAnimations()
    }

    XCTAssertTrue(host.apply(arguments: state(titles, selected: 1, fontSize: 26, reduceMotion: false)))
    XCTAssertNotNil(indicator.layer.animation(forKey: "dockSelection"))
    XCTAssertTrue(host.apply(arguments: state(titles, selected: 0, fontSize: 26, reduceMotion: true)))
    XCTAssertNil(indicator.layer.animation(forKey: "dockSelection"))
    for button in buttons {
      XCTAssertNil(try ink(in: button).layer.mask?.animation(forKey: "dockSelection"))
      XCTAssertNil(try title(in: button).layer.animation(forKey: "dockSelection"))
    }
    XCTAssertEqual(indicator.frame, buttons.first { $0.tag == 0 }?.frame)
  }

  private func centerX(_ view: UIView, key: String, at time: Double, in dock: UIView) throws -> Double {
    let slide = try XCTUnwrap(view.layer.animation(forKey: key) as? CABasicAnimation)
    let start = try XCTUnwrap(slide.fromValue as? NSNumber).doubleValue
    let end = try XCTUnwrap(slide.toValue as? NSNumber).doubleValue
    let curve = try XCTUnwrap(slide.timingFunction)
    var first = [Float](repeating: 0, count: 2)
    var second = first
    curve.getControlPoint(at: 1, values: &first)
    curve.getControlPoint(at: 2, values: &second)
    func coordinate(_ axis: Int, _ t: Double) -> Double {
      let u = 1 - t
      return 3 * u * u * t * Double(first[axis]) + 3 * u * t * t * Double(second[axis]) + t * t * t
    }
    var low = 0.0
    var high = 1.0
    for _ in 0..<24 {
      let mid = (low + high) / 2
      if coordinate(0, mid) < time { low = mid } else { high = mid }
    }
    let origin = try XCTUnwrap(view.superview).convert(.zero as CGPoint, to: dock).x
    return Double(origin) + start + (end - start) * coordinate(1, high)
  }

  private func indicator(in dock: UIView) throws -> UIView {
    let indicators = dock.subviews.filter { $0.layer is CAGradientLayer }
    XCTAssertEqual(indicators.count, 1)
    return try XCTUnwrap(indicators.first)
  }

  private func ink(in button: UIButton) throws -> UIView {
    try XCTUnwrap(button.subviews.first { $0.layer.mask != nil })
  }

  private func title(in button: UIButton) throws -> UILabel {
    try XCTUnwrap(try ink(in: button).subviews.compactMap { $0 as? UILabel }.first)
  }

  private func state(
    _ titles: [String], selected: Int, fontSize: CGFloat = 13, rightToLeft: Bool = false,
    reduceMotion: Bool = true
  ) -> [String: Any] {
    [
      "titles": titles, "selectedIndex": selected, "tint": 0xFF8DDED8, "dark": true,
      "fontSize": Double(fontSize), "rightToLeft": rightToLeft, "reduceMotion": reduceMotion,
    ]
  }
}
