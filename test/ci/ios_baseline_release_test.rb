# frozen_string_literal: true

require "minitest/autorun"
require_relative "../../scripts/ios_baseline_release"

class IOSBaselineReleaseTest < Minitest::Test
  class AppleFixture
    attr_reader :requests
    attr_writer :tester_joins_after_processing, :build_missing, :processing_state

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
        @extra_tester = @tester_joins_after_processing unless @build_missing
        @build_missing ? [] : [{ id: "build", attributes: { version: "52", processingState: @processing_state || "VALID" } }]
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
    @work = Dir.mktmpdir("release-receipt-test")
    @receipt_path = File.join(@work, "upload-receipt.json")
    @ipa_path = File.join(@work, "fixture.ipa")
    File.binwrite(@ipa_path, "offline IPA fixture")
    @ipa_digest = Digest::SHA256.file(@ipa_path).hexdigest
    @env = {
      "APPSTORE_ISSUER_ID" => "offline-issuer", "APPSTORE_API_KEY_ID" => "offline",
      "APPSTORE_API_PRIVATE_KEY" => "unused-offline-fixture", "ASC_APP_ID" => "123456",
      "BUNDLE_ID" => "com.womaninred.baseline", "TESTER_GROUP_ID" => "group",
      "TESTER_ID" => "tester", "VERSION" => "0.1.0", "BUILD_NUMBER" => "52",
      "SOURCE_SHA" => "a" * 40, "SOURCE_TREE" => "b" * 40, "EXPECTED_IPA_SHA256" => @ipa_digest,
      "UPLOAD_RUN_ID" => "1234", "UPLOAD_RECEIPT_PATH" => @receipt_path, "IPA_PATH" => @ipa_path
    }
  end

  def teardown
    FileUtils.remove_entry(@work)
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
    write_receipt
    @apple.tester_joins_after_processing = true
    error = assert_raises(IOSBaselineRelease::SafeError) { run_operation("resume") }
    assert_equal "TESTER_MEMBERSHIP_MISMATCH", error.code
    assert_equal ["GET"], @apple.requests.map(&:first).uniq
  end

  def test_confirmed_resume_assigns_once_and_status_reports_readiness
    @env["RESUME_CONFIRMATION"] = "52"
    write_receipt
    2.times { assert_equal "TESTFLIGHT_READY", run_operation("resume").fetch("code") }
    assert_equal "TESTFLIGHT_READY", run_operation("status").fetch("code")
    assert_equal [["POST", "/v1/betaGroups/group/relationships/builds"]],
                 @apple.requests.reject { |method, _| method == "GET" }
  end

  def test_resume_rejects_missing_or_malformed_receipt_before_network
    @env["RESUME_CONFIRMATION"] = "52"
    [
      [nil, "UPLOAD_RECEIPT_MISSING"],
      ["{", "UPLOAD_RECEIPT_INVALID"],
      [" " * 8193, "UPLOAD_RECEIPT_INVALID"]
    ].each do |raw, code|
      File.write(@receipt_path, raw) if raw
      error = assert_raises(IOSBaselineRelease::SafeError) { run_operation("resume") }
      assert_equal code, error.code
      assert_empty @apple.requests
    end
  end

  def test_resume_rejects_mismatched_receipt_identity_before_network
    @env["RESUME_CONFIRMATION"] = "52"
    {
      "source_sha" => "c" * 40, "source_tree" => "c" * 40, "ipa_sha256" => "c" * 64,
      "build_number" => "53", "upload_run_id" => "2345", "version" => "0.1.1",
      "asc_app_id" => "234567", "bundle_id" => "com.example.other"
    }.each do |key, bad_value|
      write_receipt(key => bad_value)
      error = assert_raises(IOSBaselineRelease::SafeError) { run_operation("resume") }
      assert_equal "UPLOAD_RECEIPT_MISMATCH", error.code, key
      assert_empty @apple.requests
    end
  end

  def test_resume_checks_the_receipt_build_id_against_apple_before_mutation
    @env["RESUME_CONFIRMATION"] = "52"
    write_receipt("asc_build_id" => "some-other-build")
    error = assert_raises(IOSBaselineRelease::SafeError) { run_operation("resume") }
    assert_equal "UPLOAD_RECEIPT_BUILD_ID_MISMATCH", error.code
    assert_equal ["GET"], @apple.requests.map(&:first).uniq
  end

  def test_resume_rejects_receipt_without_build_id_before_network
    @env["RESUME_CONFIRMATION"] = "52"
    File.write(@receipt_path, JSON.generate(receipt.reject { |key| key == "asc_build_id" }))
    error = assert_raises(IOSBaselineRelease::SafeError) { run_operation("resume") }
    assert_equal "UPLOAD_RECEIPT_BUILD_ID_INVALID", error.code
    assert_empty @apple.requests
  end

  def test_resume_rejects_invalid_receipt_build_ids_before_network
    @env["RESUME_CONFIRMATION"] = "52"
    [nil, "", "bad/id", 52].each do |id|
      write_receipt("asc_build_id" => id)
      error = assert_raises(IOSBaselineRelease::SafeError) { run_operation("resume") }
      assert_equal "UPLOAD_RECEIPT_BUILD_ID_INVALID", error.code
      assert_empty @apple.requests
    end
  end

  def test_upload_mints_receipt_before_assignment_and_keeps_it_if_assignment_is_blocked
    @apple.build_missing = true
    @apple.tester_joins_after_processing = true
    apple = @apple
    @uploader.define_singleton_method(:upload!) { |**| apple.build_missing = false }
    # The fixture adds the other tester only once the upload makes a build observable.
    error = assert_raises(IOSBaselineRelease::SafeError) { run_operation("upload") }
    assert_equal "TESTER_MEMBERSHIP_MISMATCH", error.code
    assert_equal receipt, JSON.parse(File.read(@receipt_path))
    assert_equal ["GET"], @apple.requests.map(&:first).uniq
  end

  def test_upload_rejects_unverified_ipa_before_network
    @env["EXPECTED_IPA_SHA256"] = "c" * 64
    error = assert_raises(IOSBaselineRelease::SafeError) { run_operation("upload") }
    assert_equal "UPLOAD_IPA_DIGEST_MISMATCH", error.code
    assert_empty @apple.requests
    refute File.exist?(@receipt_path)
  end

  private

  def receipt
    {
      "schema" => "ios-baseline-upload-receipt/v1", "source_sha" => "a" * 40,
      "source_tree" => "b" * 40, "ipa_sha256" => @ipa_digest, "upload_run_id" => "1234",
      "version" => "0.1.0", "build_number" => "52", "asc_app_id" => "123456",
      "bundle_id" => IOSBaselineRelease::BASELINE_BUNDLE_ID, "asc_build_id" => "build"
    }
  end

  def write_receipt(overrides = {})
    File.write(@receipt_path, JSON.generate(receipt.merge(overrides)))
  end

  def run_operation(operation)
    token_provider = ->(**) { -> { "offline" } }
    IOSBaselineRelease::JwtProvider.stub(:new, token_provider) do
      IOSBaselineRelease::Runner.new(env: @env, transport: @apple, uploader: @uploader,
        sleeper: ->(_) { flunk("Unexpected polling") }).run(operation)
    end
  end
end
