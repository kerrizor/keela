# frozen_string_literal: true

require "test_helper"
require "tmpdir"
require "fileutils"

class ReporterTest < Minitest::Test
  def setup
    @reporter = Keela::Reporter.new("methods")
    @tmpdir = Dir.mktmpdir
    @original_dir = Dir.pwd
    Dir.chdir(@tmpdir)
    FileUtils.mkdir_p("app/models")
    FileUtils.touch(["app/models/user.rb", "app/models/post.rb"])
  end

  def teardown
    Dir.chdir(@original_dir)
    FileUtils.remove_entry(@tmpdir)
  end

  def test_removed_lists_deleted_files_apart_from_deleted_methods
    removed = [["app/models/user.rb", "old_method"], ["app/models/gone.rb", "a"], ["app/models/gone.rb", "b"]]

    output, = capture_io do
      @reporter.print_diff_report([], removed, excluded_path: "excluded.yml", baseline_path: ".keela/baseline.yml")
    end
    output = Rainbow.uncolor(output)

    assert_includes output, "app/models/user.rb:\n  - old_method"
    assert_includes output, "These files no longer exist. Remove their whole entries from baseline.yml:\n  - app/models/gone.rb"
    refute_match(/gone\.rb:/, output)
  end

  def test_stale_exclusions_list_deleted_files_apart_from_deleted_methods
    stale = { "app/models/user.rb" => ["vanished_method"], "app/models/gone.rb" => ["a"] }

    output, = capture_io { @reporter.print_stale_exclusions(stale, "excluded.yml") }
    output = Rainbow.uncolor(output)

    assert_includes output, "app/models/user.rb:\n  - vanished_method"
    assert_includes output, "These files no longer exist. Remove their whole entries from excluded.yml:\n  - app/models/gone.rb"
    refute_match(/gone\.rb:/, output)
  end

  def test_removed_skips_method_list_when_only_files_were_deleted
    removed = [["app/models/gone.rb", "a"]]

    output, = capture_io do
      @reporter.print_diff_report([], removed, excluded_path: "excluded.yml", baseline_path: "baseline.yml")
    end

    refute_match(/remove entries for these methods/, output)
    assert_match(/These files no longer exist/, output)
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
