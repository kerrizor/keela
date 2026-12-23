# frozen_string_literal: true

require "parallel"
require "set"
require "yaml"

module Keela
  class Scanner
    attr_reader :strategy, :configuration, :baseline, :source_files, :unused_collection, :source_locations, :new_unused, :removed, :stale_exclusions

    DEFAULT_EXCLUDED_PATHS = [".keela/excluded.yml", "keela_excluded.yml"].freeze
    DEFAULT_BASELINE_PATHS = [".keela/baseline.yml", "keela_baseline.yml"].freeze

    # Load source files once for sharing across multiple Scanner instances.
    # Returns a hash of { filename => [lines] }.
    def self.load_source_files(configuration: Keela.configuration)
      source_files = {}

      glob_source_files(configuration).each do |filename|
        next if excluded_file?(filename, configuration) || File.directory?(filename)

        source_files[filename] = File.readlines(filename)
      end

      source_files
    end

    def self.build_file_globs(configuration)
      all_patterns = configuration.directory_patterns + configuration.include_patterns

      configuration.extensions.flat_map do |ext|
        all_patterns.map { |pattern| format(pattern, ext: ext) }
      end
    end

    # Same result as Dir.glob(build_file_globs(configuration)), walking each
    # pattern once. A brace glob such as *.{rb,haml} would not help: Dir.glob
    # expands braces before it walks.
    #
    # The order is extension-major because it flows into the concatenated source.
    #
    def self.glob_source_files(configuration)
      return [] if configuration.extensions.empty?

      patterns = configuration.directory_patterns + configuration.include_patterns
      walks = patterns.uniq.to_h do |pattern|
        filenames = Dir.glob(format(pattern, ext: "*"))
        [pattern, [filenames, fnmatch_flags_for(filenames)]]
      end

      configuration.extensions.flat_map do |ext|
        patterns.flat_map do |pattern|
          glob = format(pattern, ext: ext)
          filenames, flags = walks[pattern]
          filenames.select { |filename| File.fnmatch?(glob, filename, flags) }
        end
      end
    end
    private_class_method :glob_source_files

    # Dir.glob folds case on a case-insensitive filesystem (the macOS default),
    # so the filter has to fold too, or it drops files like USER.RB.
    #
    def self.fnmatch_flags_for(filenames)
      flags = File::FNM_PATHNAME | File::FNM_EXTGLOB
      sample = filenames.find { |filename| filename.match?(/[A-Za-z]/) }
      return flags unless sample && same_file?(sample, sample.tr("A-Za-z", "a-zA-Z"))

      flags | File::FNM_CASEFOLD
    end
    private_class_method :fnmatch_flags_for

    def self.same_file?(path, other_path)
      stat = File.lstat(path)
      other_stat = File.lstat(other_path)
      stat.dev == other_stat.dev && stat.ino == other_stat.ino
    rescue SystemCallError
      false
    end
    private_class_method :same_file?

    def self.excluded_file?(filename, configuration)
      return false if configuration.exclude_patterns.empty?

      configuration.exclude_patterns.any? do |pattern|
        File.fnmatch?(pattern, filename, File::FNM_PATHNAME | File::FNM_EXTGLOB)
      end
    end

    def initialize(strategy:, configuration: Keela.configuration, baseline: nil, source_files: nil, source_provider: nil)
      @strategy = strategy
      @configuration = configuration
      @baseline = baseline || Baseline.new(resolve_baseline_path)
      @source_files = source_files || {}
      @source_files_preloaded = !source_files.nil?
      @source_provider = source_provider
      @unused_collection = Hash.new { |hash, key| hash[key] = [] }
      @source_locations = {}  # { "file:name" => line_number }
      @new_unused = []
      @removed = []
      @stale_exclusions = Hash.new { |hash, key| hash[key] = [] }
    end

    def run(force_report: false, update_baseline: false, silent: false, quiet: false)
      return true unless should_run?

      validate_configuration!

      start = Process.clock_gettime(Process::CLOCK_MONOTONIC)

      load_source_files
      warn_if_no_definition_files
      definitions = find_definitions
      definitions = filter_excluded(definitions)

      # Determine mode: report if forced, updating baseline, or no baseline exists
      report_mode = force_report || update_baseline || !baseline.exists?

      find_unused(definitions, show_progress: report_mode && !silent && configuration.show_progress && $stdout.tty?)

      if report_mode
        elapsed = Process.clock_gettime(Process::CLOCK_MONOTONIC) - start
        unless silent || quiet
          reporter.print_full_report(unused_collection, elapsed, source_locations: source_locations)
          reporter.print_stale_exclusions(stale_exclusions, resolve_excluded_path) unless stale_exclusions.empty?
        end
        if update_baseline
          baseline.set(strategy.name, unused_collection)
          # Note: caller is responsible for calling baseline.save after all strategies run
        end
        return true
      end

      # Baseline mode: compare against known unused code
      compare_with_baseline
      unless silent
        reporter.print_diff_report(
          new_unused,
          removed,
          excluded_path: resolve_excluded_path || ".keela/excluded.yml",
          baseline_path: baseline.path,
          source_locations: source_locations
        )
      end

      reporter.print_stale_exclusions(stale_exclusions, resolve_excluded_path) unless silent || stale_exclusions.empty?

      new_unused.empty? && removed.empty? && stale_exclusions.empty?
    end

    def file_globs
      self.class.build_file_globs(configuration)
    end

    private

    def should_run?
      return true unless configuration.required_directory

      Dir.exist?(configuration.required_directory)
    end

    def validate_configuration!
      custom_directory_patterns = configuration.directory_patterns != default_directory_patterns
      has_include_patterns = !configuration.include_patterns.empty?
      has_exclude_patterns = !configuration.exclude_patterns.empty?

      return unless custom_directory_patterns && (has_include_patterns || has_exclude_patterns)

      raise ConfigurationError,
        "Cannot use include_patterns or exclude_patterns with custom directory_patterns. " \
        "Use directory_patterns for full control, OR use include/exclude to tweak the defaults."
    end

    def default_directory_patterns
      Keela::Configuration.new.directory_patterns
    end

    def reporter
      @reporter ||= Reporter.new(strategy.name)
    end

    def load_source_files
      return if @source_files_preloaded

      @source_files = self.class.load_source_files(configuration: configuration)
    end

    # On stderr even when silent, so a structured report stays parseable and a
    # strategy that checked nothing can't pass for a clean result.
    #
    def warn_if_no_definition_files
      pattern = strategy.definition_file_pattern
      return if source_files.each_key.any? { |filename| filename.match?(pattern) }

      warn "keela: #{strategy.name}: no files matched #{pattern.source}, so nothing was checked"
    end

    def find_definitions
      source_files.keys.grep(strategy.definition_file_pattern).flat_map do |filename|
        lines = source_files[filename]

        # Allow strategies to override file parsing (e.g., for YAML files)
        custom_definitions = strategy.extract_definitions_from_file(filename, lines)
        next custom_definitions if custom_definitions

        # Default: line-by-line parsing
        track_lines = configuration.source_location
        Heredoc.blank_bodies(lines).each_with_index.flat_map do |line, index|
          next [] if strategy.skip_comments? && line.strip.start_with?("#")

          result = strategy.extract_definition(line)
          # Support both single name (String) and multiple names (Array)
          Array(result).compact.map do |name|
            definition = { name: name, file: filename }
            definition[:line] = index + 1 if track_lines
            definition
          end
        end
      end
    end

    def filter_excluded(definitions)
      path = resolve_excluded_path
      return definitions unless path

      all_excluded = YAML.load_file(path, symbolize_names: true) || {}

      # Support both formats:
      # 1. Strategy-aware (new): { methods: { "file.rb": [{ name: "reason" }] } }
      # 2. Flat (legacy): { "file.rb": [{ name: "reason" }] }
      strategy_aware = all_excluded.key?(strategy.name.to_sym)
      excluded = if strategy_aware
                   all_excluded[strategy.name.to_sym] || {}
                 else
                   all_excluded # Legacy flat format
                 end

      # Stale detection is only safe for the current strategy's section. A legacy
      # flat entry may belong to another strategy, and keela runs one strategy per
      # Scanner, so flagging it here would be a false positive. Skip flat format.
      #
      detect_stale_exclusions(excluded, definitions) if strategy_aware

      definitions.reject do |h|
        excluded_for_file = excluded[h[:file].to_sym]
        excluded_for_file&.flat_map(&:keys)&.include?(h[:name].to_sym)
      end
    end

    def detect_stale_exclusions(excluded, definitions)
      present = definitions.map { |h| [h[:file].to_sym, h[:name].to_sym] }.to_set

      excluded.each do |file, entries|
        Array(entries).flat_map(&:keys).each do |name|
          next if present.include?([file, name])

          @stale_exclusions[file.to_s] << name.to_s
        end
      end
    end

    def resolve_excluded_path
      return configuration.excluded_path if configuration.excluded_path && File.exist?(configuration.excluded_path)

      # Check default locations in order of preference
      DEFAULT_EXCLUDED_PATHS.find { |path| File.exist?(path) }
    end

    def resolve_baseline_path
      return configuration.baseline_path if configuration.baseline_path && File.exist?(configuration.baseline_path)

      # Check default locations in order of preference
      DEFAULT_BASELINE_PATHS.find { |path| File.exist?(path) }
    end

    def find_unused(definitions, show_progress: false)
      # Get additional used names from strategy-specific detection
      # (e.g., I18n lazy lookup)
      additional_used = strategy.additional_used_names(source_files)

      # A strategy whose #additional_used_names enumerates every used name in one
      # pass (e.g. partials) decides purely by Set membership. Skip building the
      # derived source views and the per-definition #used? scan entirely: that
      # per-definition scan is O(N x whole-codebase) and is the hot path we are
      # avoiding here.
      #
      if strategy.detects_all_usage?
        unused = definitions.reject { |definition| additional_used.include?(definition[:name]) }
        return record_unused(unused)
      end

      # Build the source views the strategy needs here, in the parent, so that
      # the workers Parallel forks below inherit them instead of each building
      # its own copy of a string the size of the whole codebase.
      source = @source_provider ? @source_provider.call : Source.from_source_files(source_files)
      strategy.prepare(source)

      progress_label = show_progress ? "Checking #{strategy.name}" : nil

      # Settle what the strategy's token index already proves used here in the
      # parent: a Set lookup is far cheaper than shipping the definition to a
      # worker. Only the rest needs the per-definition #used? scan.
      #
      candidates = definitions.reject do |definition|
        additional_used.include?(definition[:name]) || strategy.known_used?(definition[:name], source)
      end

      unused = Parallel.flat_map(candidates, progress: progress_label) do |definition|
        strategy.used?(definition[:name], source) ? [] : definition
      end

      record_unused(unused)
    end

    # Collect the unused definitions into @unused_collection / @source_locations.
    #
    # A single logical definition can be extracted from multiple lines (e.g. the
    # same method delegated twice, or a constant declared and referenced), so
    # guard against listing the same name twice per file.
    #
    def record_unused(unused)
      unused.each do |unused_def|
        names = @unused_collection[unused_def[:file]]
        next if names.include?(unused_def[:name])

        names << unused_def[:name]
        if unused_def[:line]
          @source_locations["#{unused_def[:file]}:#{unused_def[:name]}"] = unused_def[:line]
        end
      end
    end

    def compare_with_baseline
      baseline_for_strategy = baseline.get(strategy.name)
      baseline_items = baseline_for_strategy.flat_map { |f, names| [f].product(names) }

      current_items = unused_collection.flat_map { |f, names| [f].product(names) }

      @new_unused = current_items - baseline_items
      @removed = baseline_items - current_items
    end
  end
end
