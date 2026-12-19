# frozen_string_literal: true

require "minitest/autorun"
require "stringio"
require_relative "../../scripts/ios_baseline_identity_inventory"

class IOSBaselineIdentityInventoryTest < Minitest::Test
  Inventory = AppleIdentityInventory

  class ASCFixture
    attr_reader :requests

    def initialize
      @requests = []
    end

    def get(uri, headers:)
      @requests << [uri, headers]
      query = URI.decode_www_form(uri.query).to_h
      data = case uri.path
             when "/v1/bundleIds"
               [{ id: "fixture-resource", attributes: {
                 identifier: query.fetch("filter[identifier]"), seedId: Inventory::SIGNED_BASELINE_TEAM_ID
               } }]
             when "/v1/apps"
               [{ attributes: { bundleId: Inventory::APP_IDENTIFIER } }]
             when "/v1/bundleIds/fixture-resource/bundleIdCapabilities"
               [{ attributes: { capabilityType: "APP_GROUPS" } }]
             when "/v1/bundleIds/fixture-resource/profiles"
               [{ attributes: { profileState: "ACTIVE", profileType: "IOS_APP_STORE", name: "ignore-this" } }]
             else
               raise "Unexpected GET"
             end
      Inventory::HttpTransport::Response.new(code: "200", body: JSON.generate(data: data))
    end
  end

  def test_read_only_inventory_reports_exact_identities_and_safe_profile_counts
    transport = ASCFixture.new
    result = Inventory::Inventory.new(transport: transport, token_provider: -> { "offline" }).collect
    assert_equal Inventory::SCHEMA, result.fetch("schema")
    assert_equal true, result.fetch("read_only")
    assert_equal Inventory::APP_IDENTIFIER, result.dig("identities", "app", "bundle_id", "identifier")
    assert_equal Inventory::EXTENSION_IDENTIFIER, result.dig("identities", "extension", "bundle_id", "identifier")
    assert_equal "REGISTERED", result.dig("app_store_record", "status")
    assert_equal "VERIFIED", result.dig("team", "status")
    assert_equal "UNSUPPORTED_BY_API", result.dig("app_group", "status")
    assert_equal({ "count" => 1, "states" => { "ACTIVE" => 1 }, "types" => { "IOS_APP_STORE" => 1 } },
                 result.dig("identities", "extension", "profiles"))
    assert_equal ["api.appstoreconnect.apple.com"], transport.requests.map { |request, _| request.host }.uniq
    refute_includes JSON.generate(result), "ignore-this"
  end

  def test_cli_fails_closed_without_credentials
    output = StringIO.new
    assert_equal 1, Inventory::CLI.run(env: {}, out: output)
    assert_equal "MISSING_CREDENTIALS", JSON.parse(output.string).fetch("error_code")
  end
end
