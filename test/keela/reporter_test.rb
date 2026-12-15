# frozen_string_literal: true

require "test_helper"

class ReporterTest < Minitest::Test
  def setup
    @reporter = Keela::Reporter.new("methods")
  end

  def test_print_stale_exclusions_renders_message_and_entries
    stale = { "app/models/user.rb" => ["vanished_method"] }

    output = capture_io do
      @reporter.print_stale_exclusions(stale, "excluded.yml")
    end

    combined = output[0]
    assert_match(/stale methods exclusion/, combined)
    assert_match(/excluded\.yml/, combined)
    assert_match(/vanished_method/, combined)
  end

  def test_print_stale_exclusions_reports_count
    stale = {
      "app/models/user.rb" => ["a", "b"],
      "app/models/post.rb" => ["c"]
    }

    output = capture_io do
      @reporter.print_stale_exclusions(stale, "excluded.yml")
    end

    assert_match(/3 stale/, output[0])
  end

  def test_new_unused_prints_pasteable_exclusion_entries
    new_unused = [["app/models/user.rb", "zeta"], ["app/models/user.rb", "[]="], ["app/models/actor.rb", "alpha"]]

    output, = capture_io do
      @reporter.print_diff_report(new_unused, [], excluded_path: "excluded.yml", baseline_path: "baseline.yml")
    end

    expected = <<~TEXT.chomp
      ---
        app/models/actor.rb:
          - alpha: REASON
        app/models/user.rb:
          - zeta: REASON
          - "[]=": REASON
    TEXT

    assert_includes Rainbow.uncolor(output), expected
  end

  def test_new_unused_puts_source_locations_in_yaml_comments
    new_unused = [["app/models/user.rb", "zeta"]]

    output, = capture_io do
      @reporter.print_diff_report(new_unused, [], excluded_path: "excluded.yml", baseline_path: "baseline.yml",
        source_locations: { "app/models/user.rb:zeta" => 12 })
    end

    assert_includes Rainbow.uncolor(output), "    - zeta: REASON  # app/models/user.rb:12"
  end
end
