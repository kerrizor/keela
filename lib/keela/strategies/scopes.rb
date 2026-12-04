# frozen_string_literal: true

module Keela
  module Strategies
    class Scopes < Strategy
      def name
        "scopes"
      end

      def default_definition_file_pattern
        %r{app/models}
      end

      def extract_definition(line)
        return nil unless line =~ /\bscope\s+:(\w+)/

        Regexp.last_match(1)
      end

      def usage_regex(name)
        # Whitespace-anchoring the lookbehind distinguishes a `scope :name`
        # definition (preceded by indentation whitespace) from `has_scope :name`
        # usage (preceded by `_`), which must count as a real usage.
        #
        /(?<!\sscope :)(?<!def )#{Regexp.quote(name)}\W/
      end

      # Whole words that #usage_regex matches: not after "def " or a
      # whitespace-anchored "scope :", and followed by a non-word character.
      #
      # #usage_regex also matches a name at the end of a longer word
      # (has_scope_foo for "foo"). The index leaves that case to #used?.
      #
      TOKEN_PATTERN = /(?<![A-Za-z0-9_])(?<!\sscope :)(?<!def )[A-Za-z0-9_]+(?=[^A-Za-z0-9_])/

      def prepare(source)
        source.token_set(TOKEN_PATTERN)
      end

      def known_used?(name, source)
        source.token_set(TOKEN_PATTERN).include?(name)
      end

      def skip_comments?
        true
      end
    end
  end
end
