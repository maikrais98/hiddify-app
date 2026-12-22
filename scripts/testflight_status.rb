# frozen_string_literal: true

require_relative "testflight_access"

# Only the public bundle, version, build, Apple states and presence flags leave the runner.
module LumaExternalStatus
  BUILD = "55"
  ACCESS = LumaTestFlightAccess
  module_function

  def state(value)
    value if value.is_a?(String) && /\A[A-Z][A-Z0-9_]{0,63}\z/.match?(value)
  end

  def filled(attrs, field)
    !attrs[field].to_s.strip.empty?
  end

  def probe(result, key)
    result[key] = yield
  rescue StandardError => error
    code = error.respond_to?(:code) ? error.code.to_s : ""
    result[key] = {error: /\AASC_HTTP_\d{3}\z/.match?(code) ? code : "UNAVAILABLE"}
  end

  def read(client)
    app_id = ACCESS.exact_app(client).fetch("id")
    build = ACCESS.exact_valid_build(client, app_id, BUILD)
    id = build.fetch("id")
    attrs = build.fetch("attributes")
    result = {bundle: ACCESS::BUNDLE, version: ACCESS::MARKETING_VERSION, build: BUILD,
      processing: state(attrs["processingState"]), audience: state(attrs["buildAudienceType"]),
      expired: [true, false].include?(attrs["expired"]) ? attrs["expired"] : nil}
    probe(result, :testing) do
      detail = client.get("/v1/builds/#{id}/buildBetaDetail").fetch("data").fetch("attributes")
      {external: state(detail["externalBuildState"]), internal: state(detail["internalBuildState"])}
    end
    probe(result, :review) do
      submissions = ACCESS.beta_review_submissions(client, id)
      raise "ambiguous" if submissions.size > 1
      submissions.empty? ? "NOT_SUBMITTED" : state(submissions.first.dig("attributes", "betaReviewState"))
    end
    probe(result, :groups) do
      query = URI.encode_www_form("include" => "betaGroups", "fields[betaGroups]" => "isInternalGroup")
      response = client.get("/v1/builds/#{id}?#{query}")
      raise "wrong build" unless response.dig("data", "id") == id
      groups = response.fetch("included").select { |r| r["type"] == "betaGroups" }
      {external_seen: groups.any? { |r| r.dig("attributes", "isInternalGroup") == false }}
    end
    probe(result, :review_info) do
      fields = %w[contactFirstName contactLastName contactPhone contactEmail demoAccountRequired]
      query = URI.encode_www_form("fields[betaAppReviewDetails]" => fields.join(","))
      info = client.get("/v1/apps/#{app_id}/betaAppReviewDetail?#{query}").fetch("data").fetch("attributes")
      {contact_complete: fields.first(4).all? { |f| filled(info, f) },
        demo_required: [true, false].include?(info["demoAccountRequired"]) ? info["demoAccountRequired"] : nil}
    end
    probe(result, :app_info) do
      rows = client.all_pages("/v1/apps/#{app_id}/betaAppLocalizations?limit=200")
      rows.any? { |r| %w[description feedbackEmail].all? { |f| filled(r.fetch("attributes"), f) } }
    end
    probe(result, :test_notes) do
      client.all_pages("/v1/builds/#{id}/betaBuildLocalizations?limit=200").any? do |r|
        filled(r.fetch("attributes"), "whatsNew")
      end
    end
    result
  end

  def run
    result = read(ACCESS.apple_client(ENV))
    puts JSON.generate(result)
    result.dig(:testing, :external) ? 0 : 1
  rescue StandardError
    puts JSON.generate(error: "STATUS_UNAVAILABLE")
    1
  end
end

exit LumaExternalStatus.run if $PROGRAM_NAME == __FILE__
