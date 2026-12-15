# frozen_string_literal: true

module Keela
  # Base class for detection strategies.
  #
  # Subclasses define how to find definitions and detect usage for
  # different types of code (methods, scopes, etc.)
  #
  class Strategy
    # Human-readable name for this strategy (e.g., "methods", "scopes")
    def name
      raise NotImplementedError, "#{self.class} must implement #name"
    end

    # Regex pattern to match files that may contain definitions
    # (e.g., /app\/models/ for scopes)
    #
    # Can be overridden via configuration:
    #   strategies:
    #     methods:
    #       definition_paths:
    #         - app/helpers
    #         - app/models
    #         - lib/
    #
    def definition_file_pattern
      configured_pattern || default_definition_file_pattern
    end

    # Default pattern when no configuration override is provided.
    # Subclasses should implement this instead of definition_file_pattern.
    def default_definition_file_pattern
      raise NotImplementedError, "#{self.class} must implement #default_definition_file_pattern"
    end

    # Extract a definition name from a line of code, or nil if no definition found
    def extract_definition(line)
      raise NotImplementedError, "#{self.class} must implement #extract_definition"
    end

    # Build a regex to detect usage of the given definition name
    def usage_regex(name)
      raise NotImplementedError, "#{self.class} must implement #usage_regex"
    end

    # Whether +name+ is used anywhere in +source+ (a Keela::Source).
    #
    # Defaults to matching #usage_regex against the raw source. Override when an
    # equivalent formulation is cheaper to match. An override must decide
    # exactly what #usage_regex would decide.
    #
    # @api private
    #
    def used?(name, source)
      usage_regex(name).match?(source.text)
    end

    # Whether +name+ is certainly used in +source+, decided without scanning
    # the source for this one name (typically a Set lookup in a token index
    # that #prepare built).
    #
    # An override must only return true when #used? would return true. False
    # means "not known", and the scanner then asks #used?, so a strategy whose
    # index covers only the common shapes of name stays exact.
    #
    # @api private
    #
    def known_used?(_name, _source)
      false
    end

    # Force any derived Keela::Source view this strategy needs in #used?.
    #
    # The scanner calls this once before it forks its workers, so the views are
    # built in the parent and inherited copy-on-write rather than being rebuilt
    # by every worker.
    #
    # @api private
    #
    def prepare(_source)
      nil
    end

    # Whether to skip lines that start with # (comments)
    def skip_comments?
      true
    end

    # Override this method for strategies that need custom file parsing
    # (e.g., YAML files for I18n keys).
    # Returns an array of { name:, file: } hashes, or nil to use default line-by-line parsing.
    def extract_definitions_from_file(_filepath, _lines)
      nil
    end

    # Override this method for strategies that need to detect usage through
    # patterns that can't be expressed as a simple regex (e.g., I18n lazy lookup).
    # Returns a Set of definition names that are considered "used".
    # Called with the source_files hash { filepath => [lines] }.
    def additional_used_names(_source_files)
      Set.new
    end

    # Whether #additional_used_names already collects EVERY used name in a single
    # pass, making the per-definition #used? scan redundant.
    #
    # Defaults to false: the scanner checks #additional_used_names first and then
    # falls back to #used? per definition. A strategy that returns true here is
    # declaring its #additional_used_names is complete, so the scanner skips the
    # per-definition scan entirely. This turns O(N_definitions x codebase) regex
    # scanning into a single O(codebase) pass plus Set membership tests, for
    # strategies whose usage can be enumerated in one sweep (e.g. partials).
    #
    def detects_all_usage?
      false
    end

    private

    def configured_pattern
      paths = Keela.configuration.options_for(name)["definition_paths"]
      return nil unless paths.is_a?(Array) && paths.any?

      escaped = paths.map { |p| Regexp.escape(p.to_s) }
      Regexp.new(escaped.join("|"))
    end
  end
end
