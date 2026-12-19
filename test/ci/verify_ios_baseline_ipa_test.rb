# frozen_string_literal: true

require "fileutils"
require "minitest/autorun"
require_relative "../../scripts/verify_ios_baseline_ipa"

class VerifyIOSBaselineIPATest < Minitest::Test
  Verifier = IosBaselineSignedEntitlements
  APP_ID = "com.womaninred.baseline"
  EXTENSION_ID = "#{APP_ID}.HiddifyPacketTunnel"
  GROUP = "group.#{APP_ID}"
  TEAM = "M9D72QQJ79"
  SIGNER = "offline certificate fixture"

  def test_valid_single_extension_ipa_passes
    result = inspect_ipa
    assert_equal "SIGNED_ENTITLEMENTS_VERIFIED", result.fetch(:code)
    assert_equal 1, result.fetch(:app_count)
    assert_equal 1, result.fetch(:extension_count)
    assert_match(/\A[0-9a-f]{64}\z/, result.fetch(:ipa_sha256))
  end

  def test_extra_widget_is_rejected
    reject("EXTENSION_COUNT_MISMATCH", extra_extension: true)
  end

  def test_wrong_app_group_is_rejected
    reject("SOURCE_ENTITLEMENTS_MISMATCH", app_group: "group.com.example.other")
  end

  def test_wrong_extension_bundle_id_is_rejected
    reject("BUNDLE_ID_MISMATCH", extension_id: "com.example.other")
  end

  def test_wrong_extension_version_is_rejected
    reject("VERSION_MISMATCH", version: "0.1.1")
  end

  def test_wrong_extension_build_is_rejected
    reject("BUILD_NUMBER_MISMATCH", build: "51")
  end

  def test_invalid_signature_is_rejected
    reject("SIGNATURE_INVALID", signed: false)
  end

  def test_missing_vpn_policy_is_rejected
    reject("SOURCE_ENTITLEMENTS_MISMATCH", vpn_policy: false)
  end

  private

  def reject(code, **options)
    error = assert_raises(Verifier::SafeError) { inspect_ipa(**options) }
    assert_equal code, error.code
  end

  def inspect_ipa(extra_extension: false, app_group: GROUP, extension_id: EXTENSION_ID, version: "0.1.0", build: "52",
                  signed: true, vpn_policy: true)
    Dir.mktmpdir("fixture-ipa-") do |dir|
      app = File.join(dir, "Payload", "Hiddify.app")
      extension = File.join(app, "PlugIns", "HiddifyPacketTunnel.appex")
      FileUtils.mkdir_p(extension)
      FileUtils.mkdir_p(File.join(app, "PlugIns", "HiddifyWidget.appex")) if extra_extension
      File.write(File.join(app, "Info.plist"), info(APP_ID, "0.1.0", "52"))
      File.write(File.join(extension, "Info.plist"), info(extension_id, version, build))
      ipa = File.join(dir, "candidate.ipa")
      _, stderr, status = Open3.capture3("/usr/bin/zip", "-qr", ipa, "Payload", chdir: dir)
      assert status.success?, stderr

      # Exercise the actual ZIP, plists, and entitlement rules. Only Apple signing/CMS output is synthetic.
      capture = Verifier.method(:capture!)
      inspection = lambda do |*args, **kwargs|
        case args.first
        when "/usr/bin/codesign"
          unless signed
            Verifier.fail!("SIGNATURE_INVALID") if args[1] == "--verify"
          end
          args[1] == "--verify" ? "" : plist(entitlements(bundle_id(args.last), app_group, vpn_policy))
        when "/usr/bin/security"
          plist(
            "ApplicationIdentifierPrefix" => [TEAM],
            "TeamIdentifier" => [TEAM],
            "ExpirationDate" => "2099-12-31T23:59:59Z",
            "DeveloperCertificates" => [Base64.strict_encode64(SIGNER)],
            "Entitlements" => entitlements(bundle_id(File.dirname(args.last)), GROUP, true)
          )
        else
          capture.call(*args, **kwargs)
        end
      end
      Verifier.stub(:signer_der!, SIGNER) do
        Verifier.stub(:capture!, inspection) do
          Verifier.verify_ipa!(ipa: ipa, team: TEAM, app_identifier: APP_ID, extension_identifier: EXTENSION_ID,
            app_group: GROUP, version: "0.1.0", build_number: "52")
        end
      end
    end
  end

  def bundle_id(path)
    path.end_with?(".appex") ? EXTENSION_ID : APP_ID
  end

  def info(identifier, version, build)
    plist("CFBundleIdentifier" => identifier, "CFBundleShortVersionString" => version,
      "CFBundleVersion" => build, "DTPlatformName" => "iphoneos", "CFBundleSupportedPlatforms" => ["iPhoneOS"])
  end

  def entitlements(identifier, group, vpn_policy)
    {
      "application-identifier" => "#{TEAM}.#{identifier}",
      "com.apple.developer.team-identifier" => TEAM,
      "com.apple.security.application-groups" => [group],
      "com.apple.developer.networking.networkextension" => ["packet-tunnel-provider"]
    }.tap { |values| values["com.apple.developer.networking.vpn.api"] = ["allow-vpn"] if vpn_policy }
  end

  def plist(values)
    %(<?xml version="1.0" encoding="UTF-8"?><plist version="1.0">#{xml(values)}</plist>)
  end

  def xml(value)
    case value
    when Hash
      "<dict>#{value.map { |key, entry| "<key>#{key}</key>#{xml(entry)}" }.join}</dict>"
    when Array
      "<array>#{value.map { |entry| xml(entry) }.join}</array>"
    when String
      "<string>#{value}</string>"
    else
      raise ArgumentError, "Unsupported fixture value"
    end
  end
end
