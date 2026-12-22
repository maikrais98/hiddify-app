# frozen_string_literal: true

require "minitest/autorun"
require "yaml"
require "tmpdir"
require "fileutils"
require "open3"
require "json"
require "digest"

class BlizzardReleaseControllerTest < Minitest::Test
  AURORA_BASELINE = "521274b84c55b15027de43bf2d6c28fe85731cb5"
  PREVIOUS_VISUAL_SOURCE = "bb5f0414ec3a42c5e9ea42414410d2566f445e75"
  RELEASE_VERSION = "0.1.0"
  MINIMUM_BUILD = "56"
  APPROVER = "maikrais98"
  DESIGN_SHA256 = "6ac2120d7a0b429950d2477657a5057a2f6f703d49c30fba95cf976a664108b6"
  ROOT = File.expand_path("../..", __dir__)
  WORKFLOW = File.expand_path("../../.github/workflows/ios-baseline.yml", __dir__)

  def setup
    @workflow = YAML.safe_load(File.read(WORKFLOW))
    @jobs = @workflow.fetch("jobs")
    @inputs = @workflow.fetch("on") { @workflow.fetch(true) }.fetch("workflow_dispatch").fetch("inputs")
    @release_source = @inputs.fetch("sourceSHA").fetch("default")
  end

  def test_exact_reviewed_release_pin_and_unchanged_metadata_pin
    env = @jobs.fetch("validate-source").fetch("steps").first.fetch("env")
    assert_equal @release_source, env.fetch("TRUSTED_RELEASE_SOURCE_SHA")
    assert_equal "3fb04c73f94c1174a668842ec3e50190abef6e6a", env.fetch("TRUSTED_SOURCE_SHA")
  end

  def test_owner_reference_approval_is_verified_in_the_unprivileged_controller_before_signing
    gate = @jobs.fetch("verify-release-approval")
    assert_equal "validate-source", gate.fetch("needs")
    refute gate.key?("environment")
    refute_includes gate.to_s, "secrets."

    checkout = gate.fetch("steps").find { |step| step["name"] == "Check out exact release approval controller" }
    assert_equal "${{ github.sha }}", checkout.fetch("with").fetch("ref")
    assert_equal false, checkout.fetch("with").fetch("persist-credentials")
    assert_equal 1, checkout.fetch("with").fetch("fetch-depth")

    verify = gate.fetch("steps").find { |step| step["name"] == "Verify explicit owner reference-release approval" }
    assert_equal @release_source, verify.fetch("env").fetch("EXPECTED_SOURCE_SHA")
    assert_equal RELEASE_VERSION, verify.fetch("env").fetch("EXPECTED_VERSION")
    assert_equal MINIMUM_BUILD, verify.fetch("env").fetch("EXPECTED_MINIMUM_BUILD_NUMBER")
    assert_equal APPROVER, verify.fetch("env").fetch("EXPECTED_APPROVER")
    assert_equal '${{ env.EXPECTED_REFERENCE_APPROVAL_SHA256 }}',
                 verify.fetch("env").fetch("EXPECTED_APPROVAL_SHA256")
    approval_pin = @workflow.fetch("env").fetch("EXPECTED_REFERENCE_APPROVAL_SHA256")
    if approval_pin == "pending-owner-approval"
      refute File.exist?(File.join(ROOT, "release/reference-approvals/#{@release_source}.json"))
    end
    script = verify.fetch("run")
    assert_includes script, 'release/reference-approvals/${EXPECTED_SOURCE_SHA}.json'
    assert_includes script, "scripts/verify_reference_release_approval.py"
    assert_includes script, "--expected-decision publish-testflight"
    assert_includes script, "--expected-visual-status waived-by-owner"
    assert_includes script, "ERROR_CODE=BUILD_56_OWNER_APPROVAL_REQUIRED"
    assert_includes script, '"source_tree": env["SOURCE_TREE"]'
    assert_includes script, 'release/qa-evidence'
    refute_includes script, "verify_visual_receipt.py"

    assert_equal %w[preflight-upload test-source verify-release-approval].sort,
                 Array(@jobs.fetch("sign-baseline").fetch("needs")).sort
  end

  def test_upload_secret_jobs_are_transitively_gated_by_owner_approval
    assert_equal ["test-source", "verify-release-approval"].sort,
                 Array(@jobs.fetch("preflight-upload").fetch("needs")).sort
    %w[preflight-upload sign-baseline upload-testflight resume-testflight].each do |job|
      assert transitively_depends_on?(job, "verify-release-approval"),
             "#{job} must remain downstream of the release approval gate"
    end
    refute transitively_depends_on?("metadata-testflight", "verify-release-approval")
    refute transitively_depends_on?("status-testflight", "verify-release-approval")
  end

  def test_exact_apple_toolchain_before_protected_jobs
    @jobs.each_value { |job| assert_equal "xcode-27", job.fetch("runs-on") }
    validation = @jobs.fetch("validate-source")
    refute validation.key?("environment")
    refute_includes validation.to_s, "secrets."
    probe = validation.fetch("steps").find { |step| step["name"] == "Verify available Apple toolchain" }
    refute_nil probe
    assert_equal "/Applications/Xcode_27.2.app/Contents/Developer", @workflow.fetch("env").fetch("DEVELOPER_DIR")
    signing_probe = @jobs.fetch("sign-baseline").fetch("steps").find { |step| step["name"] == "Verify checkout and pinned Apple toolchain" }
    [probe, signing_probe].each do |step|
      script = step.fetch("run")
      assert_includes script, 'test "$(uname -m)" = "arm64"'
      assert_includes script, 'test "$(xcodebuild -version)" = "$(printf \'Xcode 27.2\\nBuild version 27B52\')"'
      assert_includes script, 'test "$(xcrun --sdk iphoneos --show-sdk-version)" = "27.2"'
    end
    assert_includes @jobs.fetch("test-source").fetch("needs"), "validate-source"
    assert_includes @jobs.fetch("preflight-upload").fetch("needs"), "test-source"
    assert_includes @jobs.fetch("sign-baseline").fetch("needs"), "preflight-upload"
  end

  def test_current_source_contracts_run_before_flutter_tests_without_historical_ast_baselines
    steps = @jobs.fetch("test-source").fetch("steps")
    refute steps.any? { |step| step["name"] == "Fetch exact presentation contract baseline" }
    guard_index = steps.index { |step| step.fetch("run", "").include?("contracts=(test/ci/*.rb)") }
    refute_nil guard_index
    assert_operator guard_index, :<, steps.index { |step| step["name"] == "Run full Flutter tests" }
    assert_operator guard_index, :>, steps.index { |step| step["name"] == "Verify exact checked-out source" }
    checkout = steps.find { |step| step.key?("uses") && step.fetch("uses").start_with?("actions/checkout@") }
    assert_equal 1, checkout.fetch("with").fetch("fetch-depth")
    assert_equal false, checkout.fetch("with").fetch("persist-credentials")
  end

  def test_current_application_analysis_precedes_release
    steps = @jobs.fetch("test-source").fetch("steps")
    index = steps.index { |step| step["name"] == "Analyze application" }
    refute_nil index
    command = steps.fetch(index).fetch("run")
    assert_includes command, "flutter analyze --no-pub --no-fatal-infos --fatal-warnings"
    assert_includes command, "exit 1"
    assert_includes command, "verify_ios_baseline_qa.py analyze"
    assert_includes command, 'hiddify-6.1.0-info-baseline.txt "$ANALYZER_BASELINE_SHA256"'
    full = steps.find { |step| step["name"] == "Run full Flutter tests" }.fetch("run")
    assert_includes full, "flutter test --machine"
    assert_includes full, "verify_ios_baseline_qa.py flutter"
    assert_includes full, '"$QA_EVIDENCE_SHA256"'
    assert_operator index, :>, steps.index { |step| step["name"] == "Generate prerequisites without source drift" }
    assert_operator index, :<, steps.index { |step| step["name"] == "Run full Flutter tests" }
    assert_includes @jobs.fetch("preflight-upload").fetch("needs"), "test-source"
  end

  def test_slang_runs_before_build_runner_in_both_source_jobs
    %w[test-source sign-baseline].each do |job|
      body = @jobs.fetch(job).fetch("steps").map { |step| step["run"] }.compact.join("\n")
      slang = body.index("dart --suppress-analytics run slang")
      runner = body.index("dart --suppress-analytics run build_runner build")
      refute_nil slang, job
      refute_nil runner, job
      assert_operator slang, :<, runner, job
    end
  end

  def test_source_boundary_hydrates_the_same_digest_bound_core_as_signing
    source = @jobs.fetch("test-source")
    steps = source.fetch("steps")
    hydration_index = steps.index { |step| step["name"] == "Prepare digest-bound official iOS core" }
    refute_nil hydration_index, "The full boundary test needs actual core files in a clean checkout"
    hydration = steps.fetch(hydration_index)
    signing = @jobs.fetch("sign-baseline")
    signing_hydration = signing.fetch("steps").find { |step| step["name"] == hydration.fetch("name") }
    assert_equal signing_hydration.fetch("run"), hydration.fetch("run")
    assert_equal "${{ steps.prepare-core.outputs.framework_manifest_sha256 }}", source.fetch("outputs").fetch("framework_manifest_sha256")
    compare = signing.fetch("steps").find { |step| step["name"] == "Verify the framework manifest against the source gate" }
    assert_equal "${{ needs.test-source.outputs.framework_manifest_sha256 }}", compare.fetch("env").fetch("TESTED_MANIFEST_SHA256")
    assert_includes compare.fetch("run"), 'test "$SIGNING_MANIFEST_SHA256" = "$TESTED_MANIFEST_SHA256"'
    guard_index = steps.index { |step| step.fetch("run", "").include?("contracts=(test/ci/*.rb)") }
    assert_operator hydration_index, :<, guard_index
    refute source.key?("environment")
    refute_includes source.to_s, "secrets."
  end

  def test_protected_release_jobs_inherit_the_exact_source_and_tree_gate
    source = @jobs.fetch("validate-source")
    assert_match(/\A[0-9a-f]{40}\z/, @release_source)
    assert_match(/\A[0-9a-f]{40}\z/, @workflow.fetch("env").fetch("SOURCE_TREE"))
    checkout = source.fetch("steps").find { |step| step["name"] == "Check out the pinned release tree before protected jobs" }
    assert_equal false, checkout.fetch("with").fetch("persist-credentials")
    verify = source.fetch("steps").find { |step| step["name"] == "Verify the exact release tree before protected jobs" }
    assert_includes verify.fetch("run"), 'test "$(git rev-parse HEAD)" = "$SOURCE_SHA"'
    assert_includes verify.fetch("run"), %q[test "$(git rev-parse 'HEAD^{tree}')" = "$SOURCE_TREE"]
    %w[preflight-upload sign-baseline upload-testflight status-testflight resume-testflight metadata-testflight].each do |job|
      assert transitively_depends_on?(job, "validate-source"), job
      assert_includes @jobs.fetch(job).fetch("if"), "refs/heads/main", job
    end
  end

  def test_status_and_resume_have_disjoint_operations_and_confirmation
    assert_equal "status", @inputs.fetch("operation").fetch("default")
    assert_equal "56", @inputs.fetch("buildNumber").fetch("default")
    assert_equal false, @inputs.fetch("resumeConfirmation").fetch("required")
    status = @jobs.fetch("status-testflight")
    resume = @jobs.fetch("resume-testflight")
    assert_includes status.fetch("if"), "inputs.operation == 'status'"
    assert_includes resume.fetch("if"), "inputs.operation == 'resume'"
    assert_equal "ruby scripts/ios_baseline_release.rb status", status.fetch("steps").last.fetch("run")
    assert_equal "ruby scripts/ios_baseline_release.rb resume", resume.fetch("steps").last.fetch("run")
    refute status.fetch("steps").last.fetch("env").key?("RESUME_CONFIRMATION")
    assert_equal "${{ inputs.resumeConfirmation }}", resume.fetch("steps").last.fetch("env").fetch("RESUME_CONFIRMATION")
    assert_includes @jobs.fetch("validate-source").to_s, "RESUME_CONFIRMATION_REQUIRED"
    assert_includes @jobs.fetch("validate-source").to_s, "RESUME_UPLOAD_RECEIPT_REQUIRED"
    env = resume.fetch("env")
    assert_equal "${{ inputs.resumeUploadRunId }}", env.fetch("UPLOAD_RUN_ID")
    assert_equal "${{ inputs.resumeIpaSHA256 }}", env.fetch("EXPECTED_IPA_SHA256")
    assert_equal "ios-baseline-upload-receipt.json", env.fetch("UPLOAD_RECEIPT_PATH")
    assert_equal "read", resume.fetch("permissions").fetch("actions")
    stage = resume.fetch("steps").find { |step| step["name"] == "Stage the receipt from its trusted upload run" }
    assert_includes stage.fetch("run"), 'stage_ios_baseline_upload_receipt.py "$UPLOAD_RECEIPT_PATH"'
    refute_includes stage.to_s, "APPSTORE_API_PRIVATE_KEY"
    upload_steps = @jobs.fetch("upload-testflight").fetch("steps")
    script = File.read(File.join(ROOT, "scripts/stage_ios_baseline_upload_receipt.py"))
    ["Upload exact IPA once and prove TestFlight readiness", "Retain verified upload receipt"].each do |name|
      assert upload_steps.any? { |step| step["name"] == name }, name
      assert_includes script, %("#{name}")
    end
    receipt = upload_steps.find { |step| step["name"] == "Retain verified upload receipt" }
    assert_equal 'ios-baseline-upload-receipt-${{ inputs.sourceSHA }}-${{ inputs.buildNumber }}-attempt-${{ github.run_attempt }}',
                 receipt.fetch("with").fetch("name")
    assert_includes @workflow.fetch("concurrency").fetch("group"), "&& 'delivery'"
  end

  def test_native_build_preserves_entitlements_and_exact_build_identity
    steps = @jobs.fetch("sign-baseline").fetch("steps")
    unsigned = steps.find { |step| step["name"] == "Compile exact version without signing" }.fetch("run")
    assert_includes unsigned, "flutter build ios --release --no-codesign --config-only"
    assert_match(/--dart-define=BLIZZARD_VISUALS=true\n *git diff --exit-code HEAD -- ios\/Podfile.lock\n *\(cd ios && pod install --deployment\)/, unsigned)
    assert_includes unsigned, "git diff --exit-code HEAD -- ios/Podfile.lock"
    assert_includes unsigned, 'CURRENT_PROJECT_VERSION="$BUILD_NUMBER" MARKETING_VERSION="$VERSION"'
    assert_includes unsigned, "CODE_SIGNING_ALLOWED=NO CODE_SIGNING_REQUIRED=NO"
    %w[sign-baseline upload-testflight].each do |name|
      body = @jobs.fetch(name).fetch("steps").map { |step| step["run"] }.compact.join("\n")
      assert_includes body, "ruby scripts/verify_ios_baseline_ipa.rb"
      assert_includes body, "HiddifyPacketTunnel"
    end
  end

  def test_native_receipt_precedes_signing_and_is_bound_to_artifact
    steps = @jobs.fetch("sign-baseline").fetch("steps")
    index = steps.index { |step| step["name"] == "Capture actual unsigned native inputs" }
    refute_nil index
    assert_operator index, :>, steps.index { |step| step["name"] == "Compile exact version without signing" }
    assert_operator index, :<, steps.index { |step| step["name"] == "Archive and export without provisioning updates" }
    assert_equal "493b58a7f990b9f69491a0116208c713946ece77", @workflow.fetch("env").fetch("FLUTTER_FRAMEWORK_REVISION")
    capture = steps.fetch(index).fetch("run")
    assert_includes capture, "cmp ios/Podfile.lock ios/Pods/Manifest.lock"
    %w[ios/Podfile.lock ios/Pods/Manifest.lock ios/Runner/GeneratedPluginRegistrant.m].each { |path| assert_includes capture, path }
    assert_includes capture, "ios/Pods/Local Podspecs/*.json"
    assert_includes capture, "Pods-Runner.release.xcconfig"
    assert_includes capture, 'ENV.fetch("SOURCE_SHA")'
    assert_includes capture, 'ENV.fetch("FLUTTER_FRAMEWORK_REVISION")'
    assert_includes capture, "pod --version"
    producer = steps.find { |step| step["name"] == "Verify signed IPA and write provenance" }.fetch("run")
    assert_includes producer, "native_inputs_sha256"
    assert_includes producer, "FRAMEWORK_MANIFEST_SHA256"
    assert_includes producer, "out/framework_manifest.sha256"
    consumer = @jobs.fetch("upload-testflight").fetch("steps").find { |step| step["name"] == "Verify source, version, build, digest, and signed identity" }.fetch("run")
    assert_includes consumer, "native_inputs_sha256"
    assert_includes consumer, 'Digest::SHA256.file("out/framework_manifest.sha256")'
    assert_includes consumer, 'ENV.fetch("CORE_MANIFEST_SHA256")'
    assert_includes consumer, "NATIVE_INPUTS_MISMATCH"
    artifact = steps.find { |step| step["name"] == "Retain exact baseline candidate" }.fetch("with")
    assert_equal "out", artifact.fetch("path")
    assert_equal 7, artifact.fetch("retention-days")
  end

  def test_native_receipt_executes_and_rejects_incoherence_or_tampering
    capture = @jobs.fetch("sign-baseline").fetch("steps").find { |step| step["name"] == "Capture actual unsigned native inputs" }.fetch("run")
    consumer = @jobs.fetch("upload-testflight").fetch("steps").find { |step| step["name"] == "Verify source, version, build, digest, and signed identity" }.fetch("run")
    verify = consumer.match(/ruby -rjson -rdigest <<'RUBY'\n.*?^RUBY$/m).to_s
    refute_empty verify
    Dir.mktmpdir("native-receipt-test") do |directory|
      files = {
        "ios/Podfile.lock" => "PODS: []\n",
        "ios/Pods/Manifest.lock" => "PODS: []\n",
        "ios/Runner/GeneratedPluginRegistrant.m" => "// fixture\n",
        "ios/Pods/Local Podspecs/example.podspec.json" => "{}\n",
        "ios/Pods/Target Support Files/Pods-Runner/Pods-Runner.release.xcconfig" => "PODS_ROOT = fixture\n",
        "bin/pod" => "#!/bin/sh\nprintf '1.16.2\\n'\n"
      }
      files.each do |path, content|
        target = File.join(directory, path)
        FileUtils.mkdir_p(File.dirname(target))
        File.write(target, content)
      end
      File.chmod(0755, File.join(directory, "bin/pod"))
      assert system("git", "-C", directory, "init", "-q")
      assert system("git", "-C", directory, "add", "ios/Podfile.lock")
      assert system("git", "-C", directory, "-c", "user.name=Fixture", "-c", "user.email=fixture@example.invalid",
                    "commit", "-m", "Record fixture lock", out: File::NULL)
      env = {"COCOAPODS_VERSION" => "1.16.2", "SOURCE_SHA" => "6aa9477e98f84757b22451a12890bed898d89b84", "FLUTTER_FRAMEWORK_REVISION" => "493b58a7f990b9f69491a0116208c713946ece77", "PATH" => "#{directory}/bin:/usr/bin:/bin"}
      output, status = Open3.capture2e(env, "bash", "-e", "-c", capture, chdir: directory)
      assert status.success?, output
      root = File.join(directory, "out/native-inputs")
      manifest = File.join(root, "manifest.json")
      receipt = JSON.parse(File.read(manifest))
      assert_equal "1.16.2", receipt.fetch("cocoapods_version")
      assert_equal env.fetch("FLUTTER_FRAMEWORK_REVISION"), receipt.fetch("flutter_revision")
      assert_equal files.keys.reject { |path| path == "bin/pod" }.sort, receipt.fetch("files").map { |entry| entry.fetch("path") }.sort
      refute_includes File.read(manifest), directory
      signing_receipt = File.join(directory, "out/ios-baseline-signing-overrides.json")
      File.write(signing_receipt, JSON.generate(schema: "ios-baseline-signing-overrides/v1"))
      File.write(File.join(directory, "out/provenance.json"), JSON.generate(
        native_inputs_sha256: Digest::SHA256.file(manifest).hexdigest,
        signing_overrides_sha256: Digest::SHA256.file(signing_receipt).hexdigest))
      output, status = Open3.capture2e(env, "bash", "-e", "-c", verify, chdir: directory)
      assert status.success?, output
      File.write(signing_receipt, "tampered")
      output, status = Open3.capture2e(env, "bash", "-e", "-c", verify, chdir: directory)
      refute status.success?
      assert_includes output, "SIGNING_OVERRIDES_MISMATCH"
      File.write(signing_receipt, JSON.generate(schema: "ios-baseline-signing-overrides/v1"))
      File.write(File.join(root, "ios/Podfile.lock"), "tampered")
      output, status = Open3.capture2e(env, "bash", "-e", "-c", verify, chdir: directory)
      refute status.success?
      assert_includes output, "NATIVE_INPUTS_MISMATCH"
      File.write(File.join(directory, "ios/Pods/Manifest.lock"), "incoherent")
      _, status = Open3.capture2e(env, "bash", "-e", "-c", capture, chdir: directory)
      refute status.success?
    end
  end

  def test_actual_reviewed_aurora_receipt_is_bound_to_the_pinned_design_and_source
    manifest = File.join(ROOT, "release/design-manifests/blizzard-aurora-03.json")
    receipt = File.join(ROOT, "release/visual-receipts/#{PREVIOUS_VISUAL_SOURCE}.json")
    assert File.file?(manifest), "Missing reviewed Aurora design manifest"
    assert_equal DESIGN_SHA256, Digest::SHA256.file(manifest).hexdigest
    assert File.file?(receipt), "Missing independent Aurora visual review"
    command = ["python3", File.join(ROOT, "scripts/verify_visual_receipt.py"), "--receipt", receipt,
               "--expected-design-manifest-sha256", DESIGN_SHA256, "--expected-source-sha"]
    output, status = Open3.capture2e(*command, PREVIOUS_VISUAL_SOURCE)
    assert status.success?, output
    output, status = Open3.capture2e(*command, AURORA_BASELINE)
    refute status.success?, "The current receipt must reject the old source"
    assert_includes output, "ERROR_CODE=VISUAL_RECEIPT_INVALID"
  end

  def test_protected_workflow_entry_points_and_external_action_pins
    paths = Dir[File.join(ROOT, ".github/workflows/*.{yml,yaml}")]
    refute paths.any? { |path| File.basename(path) == "testflight.yml" }
    protected = {}
    paths.each do |path|
      jobs = YAML.safe_load(File.read(path), aliases: true).fetch("jobs")
      jobs.each do |name, job|
        ([job] + job.fetch("steps", [])).each do |step|
          action = step["uses"]
          next if !action || action.start_with?("./")
          assert_match(/@[0-9a-f]{40}\z/, action, "#{path}: #{name}")
        end
        next unless %w[release-signing release-publish].include?(job["environment"])
        protected[[File.basename(path), name]] = job
      end
    end

    baseline_jobs = %w[metadata-testflight preflight-upload sign-baseline upload-testflight status-testflight resume-testflight]
    baseline_jobs.each { |job| protected.delete(["ios-baseline.yml", job]) }
    {
      "ios-baseline-inventory.yml" => "inventory", "telemetry-probe.yml" => "probe",
      "ios-baseline-builds.yml" => "inventory", "ios-baseline-signing-inventory.yml" => "inventory",
      "ios-baseline-signing-bootstrap.yml" => "bootstrap", "ios-testflight-access.yml" => "testflight-access"
    }.each do |file, name|
      assert_includes protected.delete([file, name]).fetch("if"), "refs/heads/main", file
    end
    assert_equal "${{ false }}", protected.delete(["winget.yml", "publish"]).fetch("if")
    assert_equal "${{ false }}", protected.delete(["add_signed_microsft.yml", "upload-store-msix-to-release"]).fetch("if")
    assert_match(/\A\$\{\{ false && /, protected.delete(["signed-release.yml", "build"]).fetch("if"))
    %w[update-draft upload-release upload-to-testflight].each do |name|
      assert_includes protected.delete(["signed-release.yml", name]).fetch("needs"), "build"
    end
    status = protected.delete(["ios-testflight-status.yml", "external-status"])
    assert_equal "${{ github.ref == 'refs/heads/main' }}", status.fetch("if")
    assert_equal "release-publish", status.fetch("environment")
    assert_equal({"contents" => "read"}, status.fetch("permissions"))
    credential_steps = status.fetch("steps").select { |step| step.to_s.include?("secrets.") }
    assert_equal ["ruby scripts/testflight_status.rb > testflight-status.json"],
                 credential_steps.map { |step| step.fetch("run") }
    assert_empty protected, "Review newly introduced access to protected release environments"
  end

  private

  def transitively_depends_on?(job, dependency, visited = [])
    return true if job == dependency
    return false if visited.include?(job)

    Array(@jobs.fetch(job).fetch("needs", [])).any? do |need|
      transitively_depends_on?(need, dependency, visited + [job])
    end
  end

end
