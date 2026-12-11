# frozen_string_literal: true

module Keela
  module Strategies
    class Methods < Strategy
      def name
        "methods"
      end

      def default_definition_file_pattern
        %r{app/helpers|app/models}
      end

      def extract_definition(line)
        return nil unless line =~ /def ([^(;\s]+)/

        Regexp.last_match(1).chomp
      end

      def usage_regex(name)
        method_name = Regexp.quote(name.sub(/^self\./, ""))

        if name.end_with?("=")
          # Setter method: match assignment usage
          /(?<!def |def self\.)#{method_name.chomp("=")}\W=*/
        else
          # Regular method: match calls and symbol references
          # Matches:
          #   - Direct calls: foo(arg), obj.foo
          #   - Symbol references: :foo, :foo! (callbacks, send, etc.)
          # Excludes:
          #   - Definitions: def foo, def self.foo
          #   - Partial matches: :foobar, before_foo (via word boundary lookbehind)
          /(?<!def |def self\.)(?<![A-Za-z0-9_]):?#{method_name}(?:\W|$)/
        end
      end

      # A method name made of word characters, optionally ending in ? or !.
      # Setters (foo=) match SETTER_NAME instead. Operator methods ([], []=,
      # ==, <=>) keep the per-name regexp.
      SIMPLE_NAME = /\A[A-Za-z0-9_]+[?!]?\z/

      # A setter whose base is made of word characters (foo=). Operator methods
      # that end in "=" ([]=, ==, !=) are not setters here.
      SETTER_NAME = /\A[A-Za-z0-9_]+=\z/

      # Every place the non-setter #usage_regex can match a simple name: a whole
      # word that does not follow "def " or "def self.", plus a trailing ? or !
      # when a non-word character or the end of the source comes after it.
      #
      # The word is maximal, so a leading ":" never matters: #usage_regex
      # matches ":foo" at "foo" as well, with its optional colon left empty.
      #
      TOKEN_PATTERN = /(?<![A-Za-z0-9_])(?<!def )(?<!def self\.)[A-Za-z0-9_]+(?:[?!](?![A-Za-z0-9_]))?/

      def prepare(source)
        source.token_set(TOKEN_PATTERN)
      end

      # A token "foo" is a match of #usage_regex for "foo"; a token "foo?" is a
      # match for "foo?" and, as ? is a non-word character, for "foo" too.
      #
      # The setter regexp for "foo=" is "foo" followed by any non-word
      # character, so the same tokens "foo", "foo?" and "foo!" prove it used.
      #
      def known_used?(name, source)
        method_name = name.sub(/^self\./, "")
        return setter_known_used?(method_name.chomp("="), source) if SETTER_NAME.match?(method_name)
        return false unless SIMPLE_NAME.match?(method_name)

        tokens = source.token_set(TOKEN_PATTERN)
        return true if tokens.include?(method_name)
        return false if method_name.end_with?("?", "!")

        tokens.include?("#{method_name}?") || tokens.include?("#{method_name}!")
      end

      def skip_comments?
        false
      end

      private

      # +base+ is the setter's name without its "=".
      #
      # TOKEN_PATTERN takes a word at the very end of the source as a token,
      # but the setter regexp needs a non-word character after it.
      # Source.from_source_files ends every non-empty source with "\n", so the
      # guard only turns away a hand-built Source, which then goes to #used?.
      #
      def setter_known_used?(base, source)
        return false if source.text.end_with?(base)

        tokens = source.token_set(TOKEN_PATTERN)
        tokens.include?(base) || tokens.include?("#{base}?") || tokens.include?("#{base}!")
      end
    end
  end
end
