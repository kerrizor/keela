# frozen_string_literal: true

require "test_helper"
require "minitest/mock"

class ScannerTest < Minitest::Test
  def setup
    @strategy = Keela::Strategies::Methods.new
    @config = Keela::Configuration.new
    @scanner = Keela::Scanner.new(strategy: @strategy, configuration: @config)
  end

  def test_initializes_with_strategy
    assert_equal @strategy, @scanner.strategy
  end

  def test_initializes_with_configuration
    assert_equal @config, @scanner.configuration
  end

  def test_initializes_empty_source_files
    assert_empty @scanner.source_files
  end

  def test_initializes_empty_unused_collection
    assert_empty @scanner.unused_collection
  end

  def test_initializes_empty_new_unused
    assert_empty @scanner.new_unused
  end

  def test_initializes_empty_removed
    assert_empty @scanner.removed
  end

  def test_file_globs_includes_rb_files
    assert_includes @scanner.file_globs, "app/**/*.rb"
  end

  def test_file_globs_includes_haml_files
    assert_includes @scanner.file_globs, "app/**/*.haml"
  end

  def test_file_globs_includes_erb_files
    assert_includes @scanner.file_globs, "app/**/*.erb"
  end

  def test_file_globs_searches_app_lib_and_config
    globs = @scanner.file_globs

    assert globs.any? { |g| g.start_with?("app/") }
    assert globs.any? { |g| g.start_with?("lib/") }
    assert globs.any? { |g| g.start_with?("config/") }
  end

  def test_run_returns_true_when_required_directory_missing
    @config.required_directory = "nonexistent_directory"

    assert @scanner.run
  end

  def test_initializes_with_preloaded_source_files
    preloaded = { "app/models/user.rb" => ["def foo\n", "end\n"] }
    scanner = Keela::Scanner.new(strategy: @strategy, configuration: @config, source_files: preloaded)

    assert_equal preloaded, scanner.source_files
  end

end

class ScannerClassMethodsTest < Minitest::Test
  def setup
    @tmpdir = Dir.mktmpdir
    @original_dir = Dir.pwd
    Dir.chdir(@tmpdir)

    FileUtils.mkdir_p("app/models")
    FileUtils.mkdir_p("lib")
    File.write("app/models/user.rb", "def user_method\nend\n")
    File.write("lib/utils.rb", "def lib_method\nend\n")
  end

  def teardown
    Dir.chdir(@original_dir)
    FileUtils.rm_rf(@tmpdir)
  end

  def test_load_source_files_returns_hash_of_files
    config = Keela::Configuration.new
    source_files = Keela::Scanner.load_source_files(configuration: config)

    assert_kind_of Hash, source_files
    assert_includes source_files.keys, "app/models/user.rb"
    assert_includes source_files.keys, "lib/utils.rb"
  end

  def test_load_source_files_contains_file_contents
    config = Keela::Configuration.new
    source_files = Keela::Scanner.load_source_files(configuration: config)

    assert_equal ["def user_method\n", "end\n"], source_files["app/models/user.rb"]
  end

  def test_load_source_files_respects_exclude_patterns
    config = Keela::Configuration.new
    config.exclude_patterns = ["lib/**/*"]
    source_files = Keela::Scanner.load_source_files(configuration: config)

    assert_includes source_files.keys, "app/models/user.rb"
    refute source_files.keys.any? { |f| f.start_with?("lib/") }
  end

  def test_preloaded_source_files_skips_loading
    config = Keela::Configuration.new
    preloaded = { "app/models/fake.rb" => ["# fake content\n"] }

    strategy = Keela::Strategies::Methods.new
    scanner = Keela::Scanner.new(strategy: strategy, configuration: config, source_files: preloaded)

    # Run should use preloaded files, not load from disk
    scanner.run(force_report: true, silent: true)

    # Source files should still be the preloaded ones (not replaced by disk files)
    assert_equal preloaded, scanner.source_files
  end

  def test_partials_skip_the_usage_corpus
    files = { "app/views/users/_card.html.erb" => ["<p>Card</p>"] }
    scanner = Keela::Scanner.new(strategy: Keela::Strategies::Partials.new, source_files: files)

    Keela::Source.stub(:from_source_files, ->(*) { flunk "unexpected corpus build" }) do
      scanner.run(force_report: true, silent: true)
    end

    assert_equal ["users/card"], scanner.unused_collection.values.flatten
  end

  def test_standalone_scanner_rebuilds_the_corpus_when_files_change
    File.write("lib/utils.rb", "user_method\n")
    scanner = Keela::Scanner.new(strategy: Keela::Strategies::Methods.new)
    scanner.run(force_report: true, silent: true)
    assert_empty scanner.unused_collection

    File.write("lib/utils.rb", "")
    scanner.run(force_report: true, silent: true)
    assert_equal ["user_method"], scanner.unused_collection["app/models/user.rb"]
  end

  def test_warns_on_stderr_when_no_definition_files_match
    preloaded = { "app/models/user.rb" => ["_(\"Hello\")\n"] }
    scanner = Keela::Scanner.new(strategy: Keela::Strategies::I18nKeys.new, source_files: preloaded)

    assert_output("", /i18n_keys: no files matched .*config\/locales/) do
      scanner.run(force_report: true, silent: true)
    end
  end

  def test_does_not_warn_when_a_definition_file_matches
    preloaded = { "config/locales/en.yml" => ["en:\n", "  hello: Hello\n"] }
    scanner = Keela::Scanner.new(strategy: Keela::Strategies::I18nKeys.new, source_files: preloaded)

    assert_output("", "") { scanner.run(force_report: true, silent: true) }
  end
end

# Scanner.glob_source_files must return exactly what globbing every pattern
# once per extension returns: the same files, the same duplicates, and the same
# extension-major order, because that order flows into the concatenated source.
# Every test compares against Dir.glob(Scanner.build_file_globs(config)) on the
# same tree.
#
class ScannerGlobSourceFilesTest < Minitest::Test
  FILES = %w[
    app/models/user.rb
    app/models/LEGACY.RB
    app/models/notes.txt
    app/models/.hidden.rb
    app/.cache/cached.rb
    app/views/users/show.html.haml
    app/views/users/index.html.erb
    app/views/users/_form.html.haml
    ee/app/models/ee_user.rb
    ee/app/views/ee/show.html.haml
    lib/utils.rb
    lib/tasks/cleanup.rake
    lib/templates/feed.builder
    config/routes.rb
    config/initializers/setup.rb
    domains/billing/app/models/invoice.rb
    domains/billing/ee/lib/billing/sync.rb
    domains/billing/lib/views/receipt.html.erb
    vendor/engine/app/models/widget.rb
    vendor/engine/app/views/widget.html.haml
    Rakefile
  ].freeze

  def setup
    @tmpdir = Dir.mktmpdir
    @original_dir = Dir.pwd
    Dir.chdir(@tmpdir)

    FILES.each do |path|
      FileUtils.mkdir_p(File.dirname(path))
      File.write(path, "# #{path}\n")
    end
  end

  def teardown
    Dir.chdir(@original_dir)
    FileUtils.rm_rf(@tmpdir)
  end

  def test_matches_per_extension_globs_with_default_patterns
    config = Keela::Configuration.new

    assert_same_as_per_extension_globs(config)
  end

  def test_matches_per_extension_globs_with_include_patterns
    config = Keela::Configuration.new
    config.include_patterns = ["vendor/**/*.%<ext>s", "{ee/,}app/**/*.%<ext>s"]

    assert_same_as_per_extension_globs(config)
  end

  # The shape of the GitLab monolith's .keela/config.yml: brace alternatives in
  # the directory part, a wildcard directory, and five extensions.
  def test_matches_per_extension_globs_with_brace_patterns
    config = Keela::Configuration.new
    config.extensions = %w[rb haml erb builder rake]
    config.directory_patterns = [
      "{ee/,}app/**/*.%<ext>s",
      "{ee/,}config/**/*.%<ext>s",
      "{ee/,}lib/**/*.%<ext>s",
      "domains/*/{ee/,}{app,lib}/**/*.%<ext>s"
    ]

    assert_same_as_per_extension_globs(config)
  end

  def test_returns_files_in_extension_major_order
    config = Keela::Configuration.new
    config.include_patterns = ["vendor/**/*.%<ext>s"]

    extensions = Keela::Scanner.send(:glob_source_files, config).map { |filename| File.extname(filename).downcase }

    assert_equal %w[.rb .haml .erb], extensions.chunk_while { |a, b| a == b }.map(&:first)
  end

  # Dir.glob returns a directory whose name matches the pattern, so the filter
  # has to keep it too.
  def test_keeps_directories_named_like_source_files
    FileUtils.mkdir_p("app/models/concern.rb")
    File.write("app/models/concern.rb/inner.rb", "")

    filenames = Keela::Scanner.send(:glob_source_files, Keela::Configuration.new)

    assert_includes filenames, "app/models/concern.rb"
    assert_includes filenames, "app/models/concern.rb/inner.rb"
    assert_same_as_per_extension_globs(Keela::Configuration.new)
  end

  def test_load_source_files_skips_directories_named_like_source_files
    FileUtils.mkdir_p("app/models/concern.rb")
    File.write("app/models/concern.rb/inner.rb", "")

    source_files = Keela::Scanner.load_source_files(configuration: Keela::Configuration.new)

    refute_includes source_files.keys, "app/models/concern.rb"
    assert_includes source_files.keys, "app/models/concern.rb/inner.rb"
  end

  def test_skips_dotfiles_and_hidden_directories_like_dir_glob
    filenames = Keela::Scanner.send(:glob_source_files, Keela::Configuration.new)

    refute_includes filenames, "app/models/.hidden.rb"
    refute_includes filenames, "app/.cache/cached.rb"
  end

  def test_walks_each_unique_pattern_once
    config = Keela::Configuration.new
    config.include_patterns = ["vendor/**/*.%<ext>s", config.directory_patterns.first]
    patterns = config.directory_patterns + config.include_patterns
    expected = Dir.glob(Keela::Scanner.build_file_globs(config))

    globbed = []
    glob = Dir.method(:glob)
    spy = lambda do |pattern, *args, **kwargs|
      globbed << pattern
      glob.call(pattern, *args, **kwargs)
    end
    filenames = Dir.stub(:glob, spy) { Keela::Scanner.send(:glob_source_files, config) }

    assert_equal patterns.uniq.map { |pattern| format(pattern, ext: "*") }, globbed
    assert_operator patterns.uniq.size, :<, patterns.size
    assert_equal expected, filenames
  end

  def test_returns_nothing_without_extensions
    config = Keela::Configuration.new
    config.extensions = []

    assert_empty Keela::Scanner.send(:glob_source_files, config)
    assert_same_as_per_extension_globs(config)
  end

  # A pattern without %<ext>s globs the same way for every extension, so it
  # contributes its files once per extension, as Dir.glob over the expanded
  # globs does.
  def test_handles_patterns_without_extension_placeholder
    config = Keela::Configuration.new
    config.include_patterns = ["Rakefile", "config/routes.rb", "missing.rb"]

    filenames = Keela::Scanner.send(:glob_source_files, config)

    assert_equal 3, filenames.count("Rakefile")
    refute_includes filenames, "missing.rb"
    assert_same_as_per_extension_globs(config)
  end

  def test_load_source_files_applies_exclude_patterns_and_keeps_order
    config = Keela::Configuration.new
    config.include_patterns = ["vendor/**/*.%<ext>s", "app/**/*.%<ext>s"]
    config.exclude_patterns = ["app/views/**/_*", "vendor/**/*.haml"]

    expected = Dir.glob(Keela::Scanner.build_file_globs(config)).uniq.reject do |filename|
      Keela::Scanner.excluded_file?(filename, config)
    end

    assert_equal expected, Keela::Scanner.load_source_files(configuration: config).keys
    refute_includes expected, "app/views/users/_form.html.haml"
    refute_includes expected, "vendor/engine/app/views/widget.html.haml"
  end

  def test_instance_load_source_files_matches_class_method
    config = Keela::Configuration.new
    config.include_patterns = ["vendor/**/*.%<ext>s"]
    config.exclude_patterns = ["app/views/**/_*"]

    expected = Keela::Scanner.load_source_files(configuration: config)
    scanner = Keela::Scanner.new(strategy: Keela::Strategies::Methods.new, configuration: config)
    scanner.send(:load_source_files)

    assert_equal expected, scanner.source_files
    assert_equal expected.keys, scanner.source_files.keys
  end

  def test_folds_case_when_the_probe_finds_a_case_insensitive_filesystem
    filenames = Keela::Scanner.stub(:same_file?, true) do
      Keela::Scanner.send(:glob_source_files, Keela::Configuration.new)
    end

    assert_includes filenames, "app/models/LEGACY.RB"
  end

  def test_keeps_case_when_the_probe_finds_a_case_sensitive_filesystem
    filenames = Keela::Scanner.stub(:same_file?, false) do
      Keela::Scanner.send(:glob_source_files, Keela::Configuration.new)
    end

    refute_includes filenames, "app/models/LEGACY.RB"
  end

  def test_same_file_probe_agrees_with_the_filesystem
    swapped = "APP/MODELS/USER.RB"

    assert Keela::Scanner.send(:same_file?, "app/models/user.rb", "app/models/user.rb")
    refute Keela::Scanner.send(:same_file?, "app/models/user.rb", "lib/utils.rb")
    assert_equal File.exist?(swapped), Keela::Scanner.send(:same_file?, "app/models/user.rb", swapped)
  end

  private

  # On a case-insensitive filesystem (macOS) Dir.glob also returns
  # app/models/LEGACY.RB for *.rb, so this also checks the filter folds case
  # exactly when the filesystem does.
  def assert_same_as_per_extension_globs(config)
    expected = Dir.glob(Keela::Scanner.build_file_globs(config))

    assert_equal expected, Keela::Scanner.send(:glob_source_files, config)
  end
end

class ScannerWithMockedFilesTest < Minitest::Test
  def setup
    @strategy = Keela::Strategies::Methods.new
    @config = Keela::Configuration.new
    @scanner = Keela::Scanner.new(strategy: @strategy, configuration: @config)
  end

  def test_finds_unused_methods
    # Simulate source files
    @scanner.instance_variable_set(:@source_files, {
      "app/models/user.rb" => [
        "def used_method\n",
        "def unused_method\n"
      ],
      "app/models/post.rb" => [
        "used_method\n"  # This uses used_method
      ]
    })

    # Run the private find_definitions method
    definitions = @scanner.send(:find_definitions)

    assert_equal 2, definitions.size
    assert definitions.any? { |d| d[:name] == "used_method" }
    assert definitions.any? { |d| d[:name] == "unused_method" }
  end
end

class ScannerCommentHandlingTest < Minitest::Test
  def test_methods_strategy_skips_commented_methods
    strategy = Keela::Strategies::Methods.new
    config = Keela::Configuration.new
    scanner = Keela::Scanner.new(strategy: strategy, configuration: config)

    scanner.instance_variable_set(:@source_files, {
      "app/models/user.rb" => [
        "# def old_method\n",
        "    #     def build_audit_record_data\n",
        "def active_method\n"
      ]
    })

    definitions = scanner.send(:find_definitions)

    assert_equal ["active_method"], definitions.map { |d| d[:name] }
  end

  def test_scopes_strategy_skips_commented_scopes
    strategy = Keela::Strategies::Scopes.new
    config = Keela::Configuration.new
    scanner = Keela::Scanner.new(strategy: strategy, configuration: config)

    scanner.instance_variable_set(:@source_files, {
      "app/models/user.rb" => [
        "# scope :old_scope, -> { }\n",
        "scope :active_scope, -> { }\n"
      ]
    })

    definitions = scanner.send(:find_definitions)

    # Scopes strategy DOES skip commented lines
    assert_equal 1, definitions.size
    assert definitions.any? { |d| d[:name] == "active_scope" }
    refute definitions.any? { |d| d[:name] == "old_scope" }
  end
end

class ScannerExcludePatternsTest < Minitest::Test
  def setup
    @tmpdir = Dir.mktmpdir
    @original_dir = Dir.pwd
    Dir.chdir(@tmpdir)

    # Create test file structure
    FileUtils.mkdir_p("app/models")
    FileUtils.mkdir_p("vendor/gems")
    FileUtils.mkdir_p("tmp/cache")

    File.write("app/models/user.rb", "def user_method\nend\n")
    File.write("vendor/gems/foo.rb", "def vendor_method\nend\n")
    File.write("tmp/cache/bar.rb", "def tmp_method\nend\n")
  end

  def teardown
    Dir.chdir(@original_dir)
    FileUtils.rm_rf(@tmpdir)
  end

  def test_exclude_patterns_filters_out_matching_files
    config = Keela::Configuration.new
    config.directory_patterns = %w[**/*.rb]
    config.exclude_patterns = %w[vendor/**/* tmp/**/*]

    strategy = Keela::Strategies::Methods.new
    scanner = Keela::Scanner.new(strategy: strategy, configuration: config)

    # Access file_globs and then load files
    scanner.send(:load_source_files)

    # Should only have app/models/user.rb, not vendor or tmp files
    assert_includes scanner.source_files.keys, "app/models/user.rb"
    refute scanner.source_files.keys.any? { |f| f.start_with?("vendor/") }
    refute scanner.source_files.keys.any? { |f| f.start_with?("tmp/") }
  end

  def test_exclude_patterns_with_no_exclusions_includes_all_files
    config = Keela::Configuration.new
    config.directory_patterns = %w[**/*.rb]
    config.exclude_patterns = []

    strategy = Keela::Strategies::Methods.new
    scanner = Keela::Scanner.new(strategy: strategy, configuration: config)

    scanner.send(:load_source_files)

    assert_includes scanner.source_files.keys, "app/models/user.rb"
    assert_includes scanner.source_files.keys, "vendor/gems/foo.rb"
    assert_includes scanner.source_files.keys, "tmp/cache/bar.rb"
  end

  def test_exclude_patterns_with_specific_file_pattern
    config = Keela::Configuration.new
    config.directory_patterns = %w[**/*.rb]
    config.exclude_patterns = %w[**/foo.rb]

    strategy = Keela::Strategies::Methods.new
    scanner = Keela::Scanner.new(strategy: strategy, configuration: config)

    scanner.send(:load_source_files)

    assert_includes scanner.source_files.keys, "app/models/user.rb"
    refute_includes scanner.source_files.keys, "vendor/gems/foo.rb"
    assert_includes scanner.source_files.keys, "tmp/cache/bar.rb"
  end
end

class ScannerIncludePatternsTest < Minitest::Test
  def setup
    @tmpdir = Dir.mktmpdir
    @original_dir = Dir.pwd
    Dir.chdir(@tmpdir)

    # Create test file structure
    FileUtils.mkdir_p("app/models")
    FileUtils.mkdir_p("lib")
    FileUtils.mkdir_p("engines/billing/app/models")
    FileUtils.mkdir_p("custom/services")

    File.write("app/models/user.rb", "def user_method\nend\n")
    File.write("lib/utils.rb", "def lib_method\nend\n")
    File.write("engines/billing/app/models/invoice.rb", "def invoice_method\nend\n")
    File.write("custom/services/payment.rb", "def payment_method\nend\n")
  end

  def teardown
    Dir.chdir(@original_dir)
    FileUtils.rm_rf(@tmpdir)
  end

  def test_include_patterns_adds_to_directory_patterns
    config = Keela::Configuration.new
    config.directory_patterns = %w[app/**/*.rb lib/**/*.rb]
    config.include_patterns = %w[engines/**/*.rb]

    strategy = Keela::Strategies::Methods.new
    scanner = Keela::Scanner.new(strategy: strategy, configuration: config)

    scanner.send(:load_source_files)

    # Should have files from both directory_patterns AND include_patterns
    assert_includes scanner.source_files.keys, "app/models/user.rb"
    assert_includes scanner.source_files.keys, "lib/utils.rb"
    assert_includes scanner.source_files.keys, "engines/billing/app/models/invoice.rb"
    refute scanner.source_files.keys.any? { |f| f.start_with?("custom/") }
  end

  def test_include_patterns_with_multiple_patterns
    config = Keela::Configuration.new
    config.directory_patterns = %w[app/**/*.rb]
    config.include_patterns = %w[engines/**/*.rb custom/**/*.rb]

    strategy = Keela::Strategies::Methods.new
    scanner = Keela::Scanner.new(strategy: strategy, configuration: config)

    scanner.send(:load_source_files)

    assert_includes scanner.source_files.keys, "app/models/user.rb"
    assert_includes scanner.source_files.keys, "engines/billing/app/models/invoice.rb"
    assert_includes scanner.source_files.keys, "custom/services/payment.rb"
    refute scanner.source_files.keys.any? { |f| f.start_with?("lib/") }
  end

  def test_include_patterns_empty_does_not_change_behavior
    config = Keela::Configuration.new
    config.directory_patterns = %w[app/**/*.rb]
    config.include_patterns = []

    strategy = Keela::Strategies::Methods.new
    scanner = Keela::Scanner.new(strategy: strategy, configuration: config)

    scanner.send(:load_source_files)

    assert_includes scanner.source_files.keys, "app/models/user.rb"
    refute scanner.source_files.keys.any? { |f| f.start_with?("engines/") }
    refute scanner.source_files.keys.any? { |f| f.start_with?("custom/") }
  end

  def test_file_globs_includes_both_directory_and_include_patterns
    config = Keela::Configuration.new
    config.extensions = %w[rb]
    # Using default directory_patterns, adding include_patterns
    config.include_patterns = %w[engines/**/*.%<ext>s]

    strategy = Keela::Strategies::Methods.new
    scanner = Keela::Scanner.new(strategy: strategy, configuration: config)

    globs = scanner.file_globs

    assert_includes globs, "app/**/*.rb"
    assert_includes globs, "engines/**/*.rb"
  end
end

class ScannerSilentModeTest < Minitest::Test
  def setup
    @tmpdir = Dir.mktmpdir
    @original_dir = Dir.pwd
    Dir.chdir(@tmpdir)

    FileUtils.mkdir_p("app/models")
    File.write("app/models/user.rb", "def unused_method\nend\n")
  end

  def teardown
    Dir.chdir(@original_dir)
    FileUtils.rm_rf(@tmpdir)
  end

  def test_silent_mode_suppresses_output
    config = Keela::Configuration.new
    strategy = Keela::Strategies::Methods.new
    scanner = Keela::Scanner.new(strategy: strategy, configuration: config)

    output = capture_io do
      scanner.run(force_report: true, silent: true)
    end

    assert_empty output[0], "Expected no stdout output in silent mode"
  end

  def test_silent_mode_still_populates_unused_collection
    config = Keela::Configuration.new
    strategy = Keela::Strategies::Methods.new
    scanner = Keela::Scanner.new(strategy: strategy, configuration: config)

    scanner.run(force_report: true, silent: true)

    refute_empty scanner.unused_collection
    assert_includes scanner.unused_collection["app/models/user.rb"], "unused_method"
  end

  def test_non_silent_mode_produces_output
    config = Keela::Configuration.new
    strategy = Keela::Strategies::Methods.new
    scanner = Keela::Scanner.new(strategy: strategy, configuration: config)

    output = capture_io do
      scanner.run(force_report: true, silent: false)
    end

    refute_empty output[0], "Expected stdout output in non-silent mode"
  end
end

class ScannerShowProgressTest < Minitest::Test
  def setup
    @tmpdir = Dir.mktmpdir
    @original_dir = Dir.pwd
    Dir.chdir(@tmpdir)

    FileUtils.mkdir_p("app/models")
    File.write("app/models/user.rb", "def unused_method\nend\n")
  end

  def teardown
    Dir.chdir(@original_dir)
    FileUtils.rm_rf(@tmpdir)
  end

  def test_show_progress_false_suppresses_progress_bar
    config = Keela::Configuration.new
    config.show_progress = false
    strategy = Keela::Strategies::Methods.new
    scanner = Keela::Scanner.new(strategy: strategy, configuration: config)

    # In report mode, progress would normally show, but show_progress=false should suppress it
    output = capture_io do
      scanner.run(force_report: true, silent: false)
    end

    # The output should contain the report but NOT progress bar output
    # Progress bar output contains "Checking methods" with ANSI codes
    refute_match(/Checking methods.*\r/, output[0], "Progress bar should be suppressed when show_progress is false")
  end

  def test_show_progress_true_allows_progress_bar_in_report_mode
    config = Keela::Configuration.new
    config.show_progress = true
    strategy = Keela::Strategies::Methods.new
    scanner = Keela::Scanner.new(strategy: strategy, configuration: config)

    # This test just ensures the scanner runs without error when show_progress is true
    # Actually testing progress bar output is tricky due to TTY detection
    assert scanner.run(force_report: true, silent: false)
  end

  def test_progress_bar_is_off_when_stdout_is_not_a_tty
    config = Keela::Configuration.new
    config.show_progress = true
    scanner = Keela::Scanner.new(strategy: Keela::Strategies::Methods.new, configuration: config)

    stdout, _stderr = capture_io { scanner.run(force_report: true) }

    refute_match(/Checking methods/, stdout)
  end
end

class ScannerConfigurationValidationTest < Minitest::Test
  def setup
    @tmpdir = Dir.mktmpdir
    @original_dir = Dir.pwd
    Dir.chdir(@tmpdir)

    FileUtils.mkdir_p("app/models")
    File.write("app/models/user.rb", "def user_method\nend\n")
  end

  def teardown
    Dir.chdir(@original_dir)
    FileUtils.rm_rf(@tmpdir)
  end

  def test_raises_error_when_custom_directory_patterns_with_include_patterns
    config = Keela::Configuration.new
    config.directory_patterns = %w[src/**/*.rb]  # Custom, not default
    config.include_patterns = %w[engines/**/*.rb]

    strategy = Keela::Strategies::Methods.new
    scanner = Keela::Scanner.new(strategy: strategy, configuration: config)

    error = assert_raises(Keela::ConfigurationError) { scanner.run }
    assert_match(/Cannot use include_patterns or exclude_patterns with custom directory_patterns/, error.message)
  end

  def test_raises_error_when_custom_directory_patterns_with_exclude_patterns
    config = Keela::Configuration.new
    config.directory_patterns = %w[src/**/*.rb]  # Custom, not default
    config.exclude_patterns = %w[vendor/**/*]

    strategy = Keela::Strategies::Methods.new
    scanner = Keela::Scanner.new(strategy: strategy, configuration: config)

    error = assert_raises(Keela::ConfigurationError) { scanner.run }
    assert_match(/Cannot use include_patterns or exclude_patterns with custom directory_patterns/, error.message)
  end

  def test_allows_default_directory_patterns_with_include_patterns
    config = Keela::Configuration.new
    # Using default directory_patterns
    config.include_patterns = %w[engines/**/*.rb]

    strategy = Keela::Strategies::Methods.new
    scanner = Keela::Scanner.new(strategy: strategy, configuration: config)

    # Should not raise - this is the valid use case
    assert scanner.run
  end

  def test_allows_default_directory_patterns_with_exclude_patterns
    config = Keela::Configuration.new
    # Using default directory_patterns
    config.exclude_patterns = %w[vendor/**/*]

    strategy = Keela::Strategies::Methods.new
    scanner = Keela::Scanner.new(strategy: strategy, configuration: config)

    # Should not raise - this is the valid use case
    assert scanner.run
  end

  def test_allows_custom_directory_patterns_without_include_or_exclude
    config = Keela::Configuration.new
    config.directory_patterns = %w[app/**/*.rb]  # Custom, but no include/exclude

    strategy = Keela::Strategies::Methods.new
    scanner = Keela::Scanner.new(strategy: strategy, configuration: config)

    # Should not raise - full control mode without tweaks
    assert scanner.run
  end

  # resolve_excluded_path tests

  def test_resolve_excluded_path_returns_configured_path_when_file_exists
    Dir.mktmpdir do |dir|
      Dir.chdir(dir) do
        File.write("custom_excluded.yml", "---\n{}")

        config = Keela::Configuration.new
        config.excluded_path = "custom_excluded.yml"
        scanner = Keela::Scanner.new(strategy: @strategy, configuration: config)

        assert_equal "custom_excluded.yml", scanner.send(:resolve_excluded_path)
      end
    end
  end

  def test_resolve_excluded_path_returns_nil_when_configured_path_does_not_exist
    Dir.mktmpdir do |dir|
      Dir.chdir(dir) do
        config = Keela::Configuration.new
        config.excluded_path = "nonexistent.yml"
        scanner = Keela::Scanner.new(strategy: @strategy, configuration: config)

        assert_nil scanner.send(:resolve_excluded_path)
      end
    end
  end

  def test_resolve_excluded_path_prefers_keela_directory
    Dir.mktmpdir do |dir|
      Dir.chdir(dir) do
        Dir.mkdir(".keela")
        File.write(".keela/excluded.yml", "---\n{}")
        File.write("keela_excluded.yml", "---\n{}")

        config = Keela::Configuration.new
        scanner = Keela::Scanner.new(strategy: @strategy, configuration: config)

        assert_equal ".keela/excluded.yml", scanner.send(:resolve_excluded_path)
      end
    end
  end

  def test_resolve_excluded_path_falls_back_to_root_file
    Dir.mktmpdir do |dir|
      Dir.chdir(dir) do
        File.write("keela_excluded.yml", "---\n{}")

        config = Keela::Configuration.new
        scanner = Keela::Scanner.new(strategy: @strategy, configuration: config)

        assert_equal "keela_excluded.yml", scanner.send(:resolve_excluded_path)
      end
    end
  end

  def test_resolve_excluded_path_returns_nil_when_no_files_exist
    Dir.mktmpdir do |dir|
      Dir.chdir(dir) do
        config = Keela::Configuration.new
        scanner = Keela::Scanner.new(strategy: @strategy, configuration: config)

        assert_nil scanner.send(:resolve_excluded_path)
      end
    end
  end

  # filter_excluded tests

  def test_filter_excluded_with_strategy_aware_format
    Dir.mktmpdir do |dir|
      Dir.chdir(dir) do
        # Strategy-aware format: grouped by strategy name
        excluded_content = <<~YAML
          methods:
            "app/models/user.rb":
              - excluded_method: "Called via metaprogramming"
        YAML
        File.write("excluded.yml", excluded_content)

        config = Keela::Configuration.new
        config.excluded_path = "excluded.yml"
        strategy = Keela::Strategies::Methods.new
        scanner = Keela::Scanner.new(strategy: strategy, configuration: config)

        definitions = [
          { name: "excluded_method", file: "app/models/user.rb" },
          { name: "kept_method", file: "app/models/user.rb" }
        ]

        result = scanner.send(:filter_excluded, definitions)

        assert_equal 1, result.size
        assert_equal "kept_method", result.first[:name]
      end
    end
  end

  def test_filter_excluded_with_legacy_flat_format
    Dir.mktmpdir do |dir|
      Dir.chdir(dir) do
        # Legacy flat format: no strategy grouping
        excluded_content = <<~YAML
          "app/models/user.rb":
            - excluded_method: "Called via metaprogramming"
        YAML
        File.write("excluded.yml", excluded_content)

        config = Keela::Configuration.new
        config.excluded_path = "excluded.yml"
        strategy = Keela::Strategies::Methods.new
        scanner = Keela::Scanner.new(strategy: strategy, configuration: config)

        definitions = [
          { name: "excluded_method", file: "app/models/user.rb" },
          { name: "kept_method", file: "app/models/user.rb" }
        ]

        result = scanner.send(:filter_excluded, definitions)

        assert_equal 1, result.size
        assert_equal "kept_method", result.first[:name]
      end
    end
  end

  def test_filter_excluded_strategy_aware_only_excludes_matching_strategy
    Dir.mktmpdir do |dir|
      Dir.chdir(dir) do
        # Same name excluded for scopes, but NOT for methods
        excluded_content = <<~YAML
          scopes:
            "app/models/user.rb":
              - active: "Used dynamically"
        YAML
        File.write("excluded.yml", excluded_content)

        config = Keela::Configuration.new
        config.excluded_path = "excluded.yml"

        # Methods strategy should NOT exclude 'active'
        methods_strategy = Keela::Strategies::Methods.new
        methods_scanner = Keela::Scanner.new(strategy: methods_strategy, configuration: config)

        definitions = [{ name: "active", file: "app/models/user.rb" }]
        result = methods_scanner.send(:filter_excluded, definitions)

        assert_equal 1, result.size, "Methods strategy should not exclude 'active' when only scopes has it excluded"

        # Scopes strategy SHOULD exclude 'active'
        scopes_strategy = Keela::Strategies::Scopes.new
        scopes_scanner = Keela::Scanner.new(strategy: scopes_strategy, configuration: config)

        result = scopes_scanner.send(:filter_excluded, definitions)

        assert_equal 0, result.size, "Scopes strategy should exclude 'active'"
      end
    end
  end

  def test_filter_excluded_strategy_aware_with_multiple_strategies
    Dir.mktmpdir do |dir|
      Dir.chdir(dir) do
        # Different exclusions for different strategies
        excluded_content = <<~YAML
          methods:
            "app/models/user.rb":
              - method_only: "Excluded for methods"
          scopes:
            "app/models/user.rb":
              - scope_only: "Excluded for scopes"
        YAML
        File.write("excluded.yml", excluded_content)

        config = Keela::Configuration.new
        config.excluded_path = "excluded.yml"

        definitions = [
          { name: "method_only", file: "app/models/user.rb" },
          { name: "scope_only", file: "app/models/user.rb" },
          { name: "neither", file: "app/models/user.rb" }
        ]

        # Methods strategy excludes method_only, keeps scope_only and neither
        methods_scanner = Keela::Scanner.new(
          strategy: Keela::Strategies::Methods.new,
          configuration: config
        )
        result = methods_scanner.send(:filter_excluded, definitions)
        names = result.map { |d| d[:name] }

        assert_equal 2, result.size
        assert_includes names, "scope_only"
        assert_includes names, "neither"
        refute_includes names, "method_only"

        # Scopes strategy excludes scope_only, keeps method_only and neither
        scopes_scanner = Keela::Scanner.new(
          strategy: Keela::Strategies::Scopes.new,
          configuration: config
        )
        result = scopes_scanner.send(:filter_excluded, definitions)
        names = result.map { |d| d[:name] }

        assert_equal 2, result.size
        assert_includes names, "method_only"
        assert_includes names, "neither"
        refute_includes names, "scope_only"
      end
    end
  end

  def test_filter_excluded_returns_all_definitions_when_no_exclusion_file
    config = Keela::Configuration.new
    # No excluded_path set, no default files exist
    scanner = Keela::Scanner.new(strategy: @strategy, configuration: config)

    definitions = [
      { name: "method_a", file: "app/models/user.rb" },
      { name: "method_b", file: "app/models/user.rb" }
    ]

    result = scanner.send(:filter_excluded, definitions)

    assert_equal 2, result.size
  end

  # stale exclusion detection (strategy-aware format)

  def test_detects_stale_exclusion_when_definition_is_gone
    Dir.mktmpdir do |dir|
      Dir.chdir(dir) do
        excluded_content = <<~YAML
          methods:
            "app/models/user.rb":
              - vanished_method: "Used dynamically"
        YAML
        File.write("excluded.yml", excluded_content)

        config = Keela::Configuration.new
        config.excluded_path = "excluded.yml"
        scanner = Keela::Scanner.new(strategy: Keela::Strategies::Methods.new, configuration: config)

        # vanished_method is NOT among the current definitions
        definitions = [{ name: "still_here", file: "app/models/user.rb" }]
        scanner.send(:filter_excluded, definitions)

        assert_equal({ "app/models/user.rb" => ["vanished_method"] }, scanner.stale_exclusions)
      end
    end
  end

  def test_does_not_flag_valid_exclusion_as_stale
    Dir.mktmpdir do |dir|
      Dir.chdir(dir) do
        excluded_content = <<~YAML
          methods:
            "app/models/user.rb":
              - real_method: "Used dynamically"
        YAML
        File.write("excluded.yml", excluded_content)

        config = Keela::Configuration.new
        config.excluded_path = "excluded.yml"
        scanner = Keela::Scanner.new(strategy: Keela::Strategies::Methods.new, configuration: config)

        definitions = [{ name: "real_method", file: "app/models/user.rb" }]
        scanner.send(:filter_excluded, definitions)

        assert_empty scanner.stale_exclusions
      end
    end
  end

  def test_stale_detection_scoped_to_current_strategy
    Dir.mktmpdir do |dir|
      Dir.chdir(dir) do
        # A stale-looking methods: entry must NOT be reported during a scopes run.
        excluded_content = <<~YAML
          methods:
            "app/models/user.rb":
              - gone_method: "Used dynamically"
          scopes:
            "app/models/user.rb":
              - active: "Used dynamically"
        YAML
        File.write("excluded.yml", excluded_content)

        config = Keela::Configuration.new
        config.excluded_path = "excluded.yml"
        scanner = Keela::Scanner.new(strategy: Keela::Strategies::Scopes.new, configuration: config)

        # 'active' still exists, so the scopes section is clean; methods: is ignored.
        definitions = [{ name: "active", file: "app/models/user.rb" }]
        scanner.send(:filter_excluded, definitions)

        assert_empty scanner.stale_exclusions
      end
    end
  end

  def test_legacy_flat_entries_are_never_reported_stale
    Dir.mktmpdir do |dir|
      Dir.chdir(dir) do
        # Legacy flat format: we cannot tell which strategy an entry belongs to
        # during a single-strategy run, so stale detection is skipped entirely.
        excluded_content = <<~YAML
          "app/models/user.rb":
            - gone_method: "Used dynamically"
        YAML
        File.write("excluded.yml", excluded_content)

        config = Keela::Configuration.new
        config.excluded_path = "excluded.yml"
        scanner = Keela::Scanner.new(strategy: Keela::Strategies::Methods.new, configuration: config)

        definitions = [{ name: "something_else", file: "app/models/user.rb" }]
        scanner.send(:filter_excluded, definitions)

        assert_empty scanner.stale_exclusions
      end
    end
  end

  def test_stale_exclusion_initialized_empty
    scanner = Keela::Scanner.new(strategy: Keela::Strategies::Methods.new, configuration: Keela::Configuration.new)
    assert_empty scanner.stale_exclusions
  end

  # resolve_baseline_path tests

  def test_resolve_baseline_path_returns_configured_path_when_file_exists
    Dir.mktmpdir do |dir|
      Dir.chdir(dir) do
        File.write("custom_baseline.yml", "---\n{}")

        config = Keela::Configuration.new
        config.baseline_path = "custom_baseline.yml"
        scanner = Keela::Scanner.new(strategy: @strategy, configuration: config)

        assert_equal "custom_baseline.yml", scanner.send(:resolve_baseline_path)
      end
    end
  end

  def test_resolve_baseline_path_returns_nil_when_configured_path_does_not_exist
    Dir.mktmpdir do |dir|
      Dir.chdir(dir) do
        config = Keela::Configuration.new
        config.baseline_path = "nonexistent.yml"
        scanner = Keela::Scanner.new(strategy: @strategy, configuration: config)

        assert_nil scanner.send(:resolve_baseline_path)
      end
    end
  end

  def test_resolve_baseline_path_prefers_keela_directory
    Dir.mktmpdir do |dir|
      Dir.chdir(dir) do
        Dir.mkdir(".keela")
        File.write(".keela/baseline.yml", "---\n{}")
        File.write("keela_baseline.yml", "---\n{}")

        config = Keela::Configuration.new
        scanner = Keela::Scanner.new(strategy: @strategy, configuration: config)

        assert_equal ".keela/baseline.yml", scanner.send(:resolve_baseline_path)
      end
    end
  end

  def test_resolve_baseline_path_falls_back_to_root_file
    Dir.mktmpdir do |dir|
      Dir.chdir(dir) do
        File.write("keela_baseline.yml", "---\n{}")

        config = Keela::Configuration.new
        scanner = Keela::Scanner.new(strategy: @strategy, configuration: config)

        assert_equal "keela_baseline.yml", scanner.send(:resolve_baseline_path)
      end
    end
  end

  def test_resolve_baseline_path_returns_nil_when_no_files_exist
    Dir.mktmpdir do |dir|
      Dir.chdir(dir) do
        config = Keela::Configuration.new
        scanner = Keela::Scanner.new(strategy: @strategy, configuration: config)

        assert_nil scanner.send(:resolve_baseline_path)
      end
    end
  end
end

class ScannerDeduplicationTest < Minitest::Test
  def setup
    @tmpdir = Dir.mktmpdir
    @original_dir = Dir.pwd
    Dir.chdir(@tmpdir)

    FileUtils.mkdir_p("app/models")
  end

  def teardown
    Dir.chdir(@original_dir)
    FileUtils.remove_entry(@tmpdir)
  end

  def test_does_not_list_the_same_unused_name_twice_per_file
    # The same method is delegated in two separate statements, producing two
    # definitions that both resolve to the same unused name. The collection
    # must list it only once.
    File.write("app/models/order.rb", <<~RUBY)
      class Order
        delegate :duplicated, to: :user
        delegate :duplicated, to: :account
      end
    RUBY

    config = Keela::Configuration.new
    strategy = Keela::Strategies::Delegations.new
    scanner = Keela::Scanner.new(strategy: strategy, configuration: config)

    scanner.run(force_report: true, silent: true)

    unused = scanner.unused_collection["app/models/order.rb"]
    assert_equal 1, unused.count("duplicated"),
      "Expected 'duplicated' to appear exactly once, got: #{unused.inspect}"
  end

  def test_deduplicates_across_multiple_files_independently
    File.write("app/models/a.rb", <<~RUBY)
      class A
        delegate :shared, to: :user
        delegate :shared, to: :account
      end
    RUBY
    File.write("app/models/b.rb", <<~RUBY)
      class B
        delegate :shared, to: :user
      end
    RUBY

    config = Keela::Configuration.new
    strategy = Keela::Strategies::Delegations.new
    scanner = Keela::Scanner.new(strategy: strategy, configuration: config)

    scanner.run(force_report: true, silent: true)

    assert_equal ["shared"], scanner.unused_collection["app/models/a.rb"]
    assert_equal ["shared"], scanner.unused_collection["app/models/b.rb"]
  end
end

class ScannerMultiMethodDelegateTest < Minitest::Test
  def setup
    @tmpdir = Dir.mktmpdir
    @original_dir = Dir.pwd
    Dir.chdir(@tmpdir)

    FileUtils.mkdir_p("app/models")
  end

  def teardown
    Dir.chdir(@original_dir)
    FileUtils.remove_entry(@tmpdir)
  end

  def test_detects_all_unused_methods_in_multi_method_delegate
    File.write("app/models/order.rb", <<~RUBY)
      class Order
        delegate :name, :email, :phone, to: :user
      end
    RUBY

    config = Keela::Configuration.new
    strategy = Keela::Strategies::Delegations.new
    scanner = Keela::Scanner.new(strategy: strategy, configuration: config)

    scanner.run(force_report: true, silent: true)

    unused = scanner.unused_collection["app/models/order.rb"]
    assert_includes unused, "name"
    assert_includes unused, "email"
    assert_includes unused, "phone"
  end

  def test_detects_only_unused_methods_when_some_are_used
    File.write("app/models/order.rb", <<~RUBY)
      class Order
        delegate :name, :email, :phone, to: :user

        def display
          name
        end
      end
    RUBY

    config = Keela::Configuration.new
    strategy = Keela::Strategies::Delegations.new
    scanner = Keela::Scanner.new(strategy: strategy, configuration: config)

    scanner.run(force_report: true, silent: true)

    unused = scanner.unused_collection["app/models/order.rb"]
    refute_includes unused, "name"
    assert_includes unused, "email"
    assert_includes unused, "phone"
  end
end

class ScannerUsageDetectionTest < Minitest::Test
  # A strategy that records how the scanner drove it.
  class RecordingStrategy < Keela::Strategies::Methods
    attr_reader :prepared, :asked

    def initialize
      super
      @prepared = []
      @asked = []
    end

    def prepare(source)
      @prepared << source
    end

    def used?(definition_name, source)
      @asked << definition_name
      super
    end
  end

  def setup
    @strategy = RecordingStrategy.new
    @scanner = Keela::Scanner.new(strategy: @strategy, configuration: Keela::Configuration.new)
    @scanner.instance_variable_set(:@source_files, {
      "app/models/user.rb" => ["def used_method\n", "def unused_method\n"],
      "app/models/post.rb" => ["used_method\n"]
    })
  end

  def test_prepares_the_source_once_in_the_parent_before_forking_workers
    @scanner.send(:find_unused, @scanner.send(:find_definitions))

    assert_equal 1, @strategy.prepared.size
  end

  def test_per_definition_work_happens_in_forked_workers
    # Nothing #used? records survives back to the parent, which is the reason
    # #prepare has to build the source views before the fork rather than
    # letting each worker build its own.
    @scanner.send(:find_unused, @scanner.send(:find_definitions))

    assert_empty @strategy.asked
  end

  def test_routes_usage_detection_through_used?
    always_used = Class.new(Keela::Strategies::Methods) do
      def used?(_definition_name, _source) = true
    end.new
    # #known_used? is only a shortcut for names #used? would accept, so a
    # strategy that never finds a usage must not claim one in its index either.
    never_used = Class.new(Keela::Strategies::Methods) do
      def used?(_definition_name, _source) = false
      def known_used?(_definition_name, _source) = false
    end.new

    assert_empty unused_names_with(always_used)
    assert_equal %w[unused_method used_method], unused_names_with(never_used).sort
  end

  def test_skips_used_for_names_the_index_already_knows_are_used
    indexed = Class.new(Keela::Strategies::Methods) do
      def used?(_definition_name, _source) = false
      def known_used?(definition_name, _source) = definition_name == "used_method"
    end.new

    assert_equal %w[unused_method], unused_names_with(indexed)
  end

  def test_prepares_the_same_source_it_then_matches_against
    @scanner.send(:find_unused, @scanner.send(:find_definitions))
    source = @strategy.prepared.first

    assert_kind_of Keela::Source, source
    assert_includes source.text, "def used_method"
    assert_includes source.text, "used_method\n"
  end

  def test_builds_the_source_from_every_line_of_every_file
    @scanner.send(:find_unused, @scanner.send(:find_definitions))

    assert_equal "def used_method\ndef unused_method\nused_method\n",
      @strategy.prepared.first.text
  end

  def test_finds_the_unused_method_and_not_the_used_one
    @scanner.send(:find_unused, @scanner.send(:find_definitions))

    assert_equal({ "app/models/user.rb" => ["unused_method"] }, @scanner.unused_collection)
  end

  private

  def unused_names_with(strategy)
    scanner = Keela::Scanner.new(strategy: strategy, configuration: Keela::Configuration.new)
    scanner.instance_variable_set(:@source_files, @scanner.source_files)
    scanner.send(:find_unused, scanner.send(:find_definitions))
    scanner.unused_collection.values.flatten
  end
end

class ScannerStaleExclusionRunTest < Minitest::Test
  def setup
    @tmpdir = Dir.mktmpdir
    @original_dir = Dir.pwd
    Dir.chdir(@tmpdir)

    FileUtils.mkdir_p("app/models")
    # A clean model: no unused methods.
    File.write("app/models/user.rb", <<~RUBY)
      class User
        def real_method
        end

        def caller
          real_method
        end
      end
    RUBY

    # Baseline matches current state (no new/removed unused).
    File.write(".keela_baseline.yml", "---\n{}")

    # Excluded file references a method that no longer exists.
    File.write("excluded.yml", <<~YAML)
      methods:
        "app/models/user.rb":
          - vanished_method: "Used dynamically"
    YAML
  end

  def teardown
    Dir.chdir(@original_dir)
    FileUtils.remove_entry(@tmpdir)
  end

  def test_baseline_mode_fails_when_stale_exclusion_present
    config = Keela::Configuration.new
    config.excluded_path = "excluded.yml"
    config.baseline_path = ".keela_baseline.yml"
    scanner = Keela::Scanner.new(strategy: Keela::Strategies::Methods.new, configuration: config)

    result = scanner.run(silent: true)

    refute result, "Baseline run should fail (return false) when a stale exclusion is present"
    assert_equal({ "app/models/user.rb" => ["vanished_method"] }, scanner.stale_exclusions)
  end
end

class ScannerImplicitMethodsTest < Minitest::Test
  def setup
    @tmpdir = Dir.mktmpdir
    @original_dir = Dir.pwd
    Dir.chdir(@tmpdir)

    FileUtils.mkdir_p("app/models")
    File.write("app/models/widget.rb", <<~RUBY)
      class Widget
        def self.inherited(subclass)
          super
        end

        def initialize(name)
          @name = name
        end

        def method_missing(name, *args)
          super
        end

        def never_called; end
      end
    RUBY
    File.write("app/models/app.rb", "Widget.new('x')\n")
  end

  def teardown
    Dir.chdir(@original_dir)
    FileUtils.remove_entry(@tmpdir)
  end

  def test_methods_ruby_calls_implicitly_are_not_reported
    scanner = Keela::Scanner.new(strategy: Keela::Strategies::Methods.new, configuration: Keela::Configuration.new)

    scanner.run(force_report: true, silent: true)

    assert_equal({ "app/models/widget.rb" => ["never_called"] }, scanner.unused_collection)
  end

  def test_no_implicit_method_is_reported
    defs = Keela::Strategies::Methods::IMPLICIT_METHODS.map { |name| "  def #{name}(*); end\n" }
    File.write("app/models/protocols.rb", "class Protocols\n#{defs.join}  def never_called; end\nend\n")
    scanner = Keela::Scanner.new(strategy: Keela::Strategies::Methods.new, configuration: Keela::Configuration.new)

    scanner.run(force_report: true, silent: true)

    assert_equal ["never_called"], scanner.unused_collection["app/models/protocols.rb"]
  end

  def test_excluding_an_implicit_method_is_not_a_stale_exclusion
    File.write("excluded.yml", <<~YAML)
      methods:
        "app/models/widget.rb":
          - method_missing: "Ruby hook"
          - never_called: "Kept for now"
    YAML
    File.write(".keela_baseline.yml", "---\n{}")
    config = Keela::Configuration.new
    config.excluded_path = "excluded.yml"
    scanner = Keela::Scanner.new(strategy: Keela::Strategies::Methods.new, configuration: config,
      baseline: Keela::Baseline.new(".keela_baseline.yml"))

    assert scanner.run(silent: true)
    assert_empty scanner.stale_exclusions
  end
end

class ScannerHeredocTest < Minitest::Test
  def scan(strategy, files)
    scanner = Keela::Scanner.new(strategy: strategy, configuration: Keela::Configuration.new, source_files: files)
    scanner.run(force_report: true, silent: true)
    scanner.unused_collection
  end

  def test_constants_inside_a_heredoc_are_not_definitions
    files = {
      "lib/schema_loader.rb" => <<~RUBY.lines
        class SchemaLoader
          TABLE = "schema_migrations"

          def load
            execute(<<~SQL.squish)
              CREATE TABLE \#{TABLE}
              ENGINE = ReplacingMergeTree(applied_at)
            SQL
          end

          UNUSED_AFTER = 1
        end
      RUBY
    }

    assert_equal({ "lib/schema_loader.rb" => ["UNUSED_AFTER"] }, scan(Keela::Strategies::Constants.new, files))
  end

  def test_definitions_inside_a_multi_line_string_are_not_reported
    files = {
      "app/models/query.rb" => <<~RUBY.lines
        class Query
          SQL = "
            SELECT 1
            SETTINGS = 1
          "

          TEMPLATE = %Q{
            def fake_method
            end
          }

          def run
            [SQL, TEMPLATE]
          end
        end

        Query.new.run
      RUBY
    }

    assert_equal({}, scan(Keela::Strategies::Methods.new, files))
    assert_equal({}, scan(Keela::Strategies::Constants.new, files))
  end

  def test_methods_inside_a_heredoc_are_not_definitions
    files = {
      "app/models/doc.rb" => <<~RUBY.lines
        class Doc
          EXAMPLE = <<~RUBY_EXAMPLE
            def not_a_method
            end
          RUBY_EXAMPLE

          def really_unused
          end
        end
      RUBY
    }

    assert_equal ["really_unused"], scan(Keela::Strategies::Methods.new, files)["app/models/doc.rb"]
  end

  def test_delegations_inside_a_heredoc_are_not_definitions
    files = {
      "app/models/doc.rb" => <<~RUBY.lines
        class Doc
          TEMPLATE = <<~TEXT
            delegate :not_real, to: :user
          TEXT
          delegate :really_unused, to: :user
        end
      RUBY
    }

    assert_equal ["really_unused"], scan(Keela::Strategies::Delegations.new, files)["app/models/doc.rb"]
  end

  def test_definition_after_a_heredoc_keeps_its_line_number
    config = Keela::Configuration.new
    config.source_location = true
    files = { "lib/a.rb" => "X = <<~SQL\n  INSIDE = 1\nSQL\nAFTER = 2\n".lines }
    scanner = Keela::Scanner.new(strategy: Keela::Strategies::Constants.new, configuration: config, source_files: files)

    definitions = scanner.send(:find_definitions)

    assert_equal [["X", 1], ["AFTER", 4]], definitions.map { |d| [d[:name], d[:line]] }
  end
end

class ScannerRspecPredicateMatcherTest < Minitest::Test
  def test_methods_called_through_predicate_matchers_are_not_reported
    files = {
      "app/models/cart.rb" => <<~RUBY.lines,
        class Cart
          def has_item?(name) = true
          def has_no_coupon? = true
          def empty? = true
          def checked_out? = false
          def admin? = false
          def exists? = true
          def has_gift_wrap? = false
        end
      RUBY
      "spec/models/cart_spec.rb" => <<~RUBY.lines
        RSpec.describe Cart do
          it { is_expected.to have_item("apple") }
          it { is_expected.to have_no_coupon }
          it { is_expected.to be_empty }
          it { is_expected.not_to be_checked_out }
          it { is_expected.not_to be_an_admin }
          it { is_expected.to be_exist }
        end
      RUBY
    }
    scanner = Keela::Scanner.new(strategy: Keela::Strategies::Methods.new, configuration: Keela::Configuration.new,
      source_files: files)

    scanner.run(force_report: true, silent: true)

    assert_equal({ "app/models/cart.rb" => ["has_gift_wrap?"] }, scanner.unused_collection)
  end
end
