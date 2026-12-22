# frozen_string_literal: true
require "minitest/autorun"
require "yaml"
require_relative "../../scripts/testflight_status"

class StatusTest < Minitest::Test
  def setup
    @app = {"id"=>"A", "attributes"=>{"bundleId"=>LumaTestFlightAccess::BUNDLE}}
    @build = {"id"=>"B", "attributes"=>{"version"=>"55", "processingState"=>"VALID", "expired"=>false}}
    @submissions = []
    @calls = []
  end

  def all_pages(path)
    @calls << path
    case path
    when %r{^/v1/apps\?} then [@app]
    when %r{^/v1/builds\?} then [@build]
    when %r{^/v1/betaAppReviewSubmissions\?} then @submissions
    when %r{^/v1/apps/A/betaAppLocalizations} then [{"attributes"=>{"description"=>"private", "feedbackEmail"=>"private"}}]
    when %r{^/v1/builds/B/betaBuildLocalizations} then []
    else flunk path
    end
  end

  def get(path)
    @calls << path
    data = case path.split("?").first
    when "/v1/builds/B" then @build
    when "/v1/builds/B/app" then @app
    when "/v1/builds/B/preReleaseVersion" then {"attributes"=>{"version"=>"0.1.0", "platform"=>"IOS"}}
    when "/v1/builds/B/buildBetaDetail"
      {"attributes"=>{"internalBuildState"=>"IN_BETA_TESTING","externalBuildState"=>"READY_FOR_BETA_SUBMISSION"}}
    when "/v1/apps/A/betaAppReviewDetail"
      raise LumaTestFlightAccess::SafeError, "ASC_HTTP_403" if @denied
      {"attributes"=>{"contactFirstName"=>"private","contactEmail"=>"private","demoAccountRequired"=>false}}
    else flunk path
    end
    {"data"=>data, "included"=>[{"type"=>"betaGroups","attributes"=>{"isInternalGroup"=>false}}]}
  end

  def test_status_only
    r = LumaExternalStatus.read(self)
    assert_equal "READY_FOR_BETA_SUBMISSION", r.dig(:testing,:external)
    assert_equal "IN_BETA_TESTING", r.dig(:testing,:internal)
    assert_equal "NOT_SUBMITTED", r[:review]
    assert_equal false, r[:expired]
    assert_equal true, r.dig(:groups,:external_seen)
    assert_equal false, r.dig(:review_info,:contact_complete)
    assert_equal true, r[:app_info]
    assert_equal false, r[:test_notes]
    refute_includes JSON.generate(r), "private"
    refute_match(/individualTesters|betaTesters|demoAccountPassword/, @calls.join)
  end

  def test_existing_and_unavailable
    @denied = true
    @submissions << {"attributes"=>{"betaReviewState"=>"IN_REVIEW"}}
    r = LumaExternalStatus.read(self)
    assert_equal "IN_REVIEW", r[:review]
    assert_equal "ASC_HTTP_403", r.dig(:review_info,:error)
    @submissions << {}
    assert_equal "UNAVAILABLE", LumaExternalStatus.read(self).dig(:review,:error)
  end

  def test_identity
    @build["attributes"]["version"]="54"
    assert_raises(LumaTestFlightAccess::SafeError) { LumaExternalStatus.read(self) }
    refute @calls.any? { |p| p.include?("buildBetaDetail") }
  end

  def test_scope
    source = File.read(File.expand_path("../../scripts/testflight_status.rb", __dir__))
    refute_match(/\.post\b|\.delete\b|\.patch\b|\.put\b|\.invite\b|\.submit_beta_review\b/, source)
    yaml = File.read(File.expand_path("../../.github/workflows/ios-testflight-status.yml", __dir__))
    refute_match(/TESTER_EMAIL|release-signing|inputs\.|workflow_call|pull_request/, yaml)
    job = YAML.safe_load(yaml).fetch("jobs").fetch("external-status")
    assert_equal "release-publish",job.fetch("environment")
    assert_equal({"contents"=>"read"},job.fetch("permissions"))
    assert_includes job.fetch("if"),"refs/heads/main"
  end
end
