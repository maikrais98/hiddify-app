# frozen_string_literal: true

require "minitest/autorun"
require_relative "../../scripts/ios_baseline_release"

class IOSBaselineReleaseTest < Minitest::Test
  class AppleFixture
    attr_reader :requests
    attr_writer :tester_joins_after_processing

    def initialize
      @requests = []
      @assigned = false
    end

    def request(method:, url:, body:, **)
      path = URI(url).path
      @requests << [method, path]
      if method == "POST"
        raise "Unexpected mutation" unless path == "/v1/betaGroups/group/relationships/builds" &&
          JSON.parse(body) == { "data" => [{ "type" => "builds", "id" => "build" }] }

        @assigned = true
        return IOSBaselineRelease::Response.new(status: 204, headers: {}, body: "")
      end

      data = case path
      when "/v1/apps"
        [{ id: "123456", attributes: { bundleId: "com.womaninred.baseline" } }]
      when "/v1/betaGroups"
        [{ id: "group", attributes: { isInternalGroup: true } }]
      when "/v1/betaGroups/group/betaTesters"
        @extra_tester ? [{ id: "tester" }, { id: "other" }] : [{ id: "tester" }]
      when "/v1/preReleaseVersions"
        [{ id: "version", attributes: { version: "0.1.0", platform: "IOS" } }]
      when "/v1/builds"
        @extra_tester = @tester_joins_after_processing
        [{ id: "build", attributes: { version: "52", processingState: "VALID" } }]
      when "/v1/betaGroups/group/builds"
        @assigned ? [{ id: "build" }] : []
      when "/v1/builds/build/buildBetaDetail"
        { attributes: { internalBuildState: "READY_FOR_BETA_TESTING" } }
      else
        raise "Unexpected request path: #{path}"
      end
      IOSBaselineRelease::Response.new(status: 200, headers: {}, body: JSON.generate(data: data))
    end
  end

  def setup
    @apple = AppleFixture.new
    @uploader = Object.new
    def @uploader.upload!(**)
      raise "Unexpected upload"
    end
    @env = {
      "APPSTORE_ISSUER_ID" => "offline-issuer", "APPSTORE_API_KEY_ID" => "offline",
      "APPSTORE_API_PRIVATE_KEY" => "unused-offline-fixture", "ASC_APP_ID" => "123456",
      "BUNDLE_ID" => "com.womaninred.baseline", "TESTER_GROUP_ID" => "group",
      "TESTER_ID" => "tester", "VERSION" => "0.1.0", "BUILD_NUMBER" => "52"
    }
  end

  def test_unassigned_status_uses_only_get_even_with_resume_confirmation
    @env["RESUME_CONFIRMATION"] = "52"
    receipt = run_operation("status")
    assert_equal "TESTFLIGHT_STATUS", receipt.fetch("code")
    assert_equal false, receipt.fetch("assigned")
    assert_equal ["GET"], @apple.requests.map(&:first).uniq
  end

  def test_read_only_client_rejects_post_before_transport
    client = IOSBaselineRelease::Client.new(transport: @apple, token_provider: -> { "offline" },
      read_only: true)
    error = assert_raises(IOSBaselineRelease::SafeError) { client.post("/v1/anything", {}) }
    assert_equal "ASC_READ_ONLY", error.code
    assert_empty @apple.requests
  end

  def test_resume_needs_matching_build_confirmation_before_network
    [nil, "51"].each do |confirmation|
      @env["RESUME_CONFIRMATION"] = confirmation
      error = assert_raises(IOSBaselineRelease::SafeError) { run_operation("resume") }
      assert_equal "RESUME_CONFIRMATION_REQUIRED", error.code
      assert_empty @apple.requests
    end
  end

  def test_resume_rechecks_tester_before_assigning_the_processed_build
    @env["RESUME_CONFIRMATION"] = "52"
    @apple.tester_joins_after_processing = true
    error = assert_raises(IOSBaselineRelease::SafeError) { run_operation("resume") }
    assert_equal "TESTER_MEMBERSHIP_MISMATCH", error.code
    assert_equal ["GET"], @apple.requests.map(&:first).uniq
  end

  def test_confirmed_resume_assigns_once_and_status_reports_readiness
    @env["RESUME_CONFIRMATION"] = "52"
    2.times { assert_equal "TESTFLIGHT_READY", run_operation("resume").fetch("code") }
    assert_equal "TESTFLIGHT_READY", run_operation("status").fetch("code")
    assert_equal [["POST", "/v1/betaGroups/group/relationships/builds"]],
                 @apple.requests.reject { |method, _| method == "GET" }
  end

  private

  def run_operation(operation)
    token_provider = ->(**) { -> { "offline" } }
    IOSBaselineRelease::JwtProvider.stub(:new, token_provider) do
      IOSBaselineRelease::Runner.new(env: @env, transport: @apple, uploader: @uploader,
        sleeper: ->(_) { flunk("Unexpected polling") }).run(operation)
    end
  end
end
