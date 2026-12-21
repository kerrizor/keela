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
        # def must start the statement, after only plain words such as
        # "private", so a def inside a regex or string is not read.
        #
        return nil unless line =~ /\A\s*(?:\w+\s+)*def\s+([^(;\s]+)/

        Regexp.last_match(1).chomp
      end

      def usage_regex(name)
        bare_name = name.sub(/^self\./, "")
        method_name = Regexp.quote(bare_name)

        # []= is called as h[k] = v, so it never appears by name. It keeps the
        # loose setter match until index calls are detected (#154).
        #
        if SETTER_NAME.match?(bare_name) || bare_name == "[]="
          # Setter method: match assignment usage. #setter_known_used? relies on
          # this having no left word boundary, so change both together.
          #
          /(?<!def |def self\.)#{method_name.chomp("=")}\W=*/
        else
          # Regular method: match calls and symbol references
          # Matches:
          #   - Direct calls: foo(arg), obj.foo
          #   - Symbol references: :foo, :foo! (callbacks, send, etc.)
          # Excludes:
          #   - Definitions: def foo, def self.foo
          #   - Partial matches: :foobar, before_foo (via word boundary lookbehind)
          #   - Operators inside longer operators: == in === or <=>
          if bare_name.match?(/\A\w/)
            /(?<!def |def self\.)(?<![A-Za-z0-9_]):?#{method_name}(?:\W|$)/
          else
            /(?<!def |def self\.)(?<![A-Za-z0-9_=<>!~]):?#{method_name}(?![=~>])(?:\W|$)/
          end
        end
      end

      # A method name made of word characters, optionally ending in ? or !.
      # Setters (foo=) match SETTER_NAME instead. Operator methods ([], []=,
      # ==, <=>) keep the per-name regexp.
      SIMPLE_NAME = /\A[A-Za-z0-9_]+[?!]?\z/

      SETTER_NAME = /\A[A-Za-z0-9_]+=\z/

      # Every place the non-setter #usage_regex can match a simple name: a whole
      # word that does not follow "def " or "def self.", plus a trailing ? or !
      # when a non-word character or the end of the source comes after it.
      #
      # The word is maximal, so a leading ":" never matters: #usage_regex
      # matches ":foo" at "foo" as well, with its optional colon left empty.
      #
      TOKEN_PATTERN = /(?<![A-Za-z0-9_])(?<!def )(?<!def self\.)[A-Za-z0-9_]+(?:[?!](?![A-Za-z0-9_]))?/

      IMPLICIT_METHODS = %w[
        initialize initialize_copy initialize_dup initialize_clone
        method_missing respond_to_missing? const_missing
        inherited included extended prepended
        method_added method_removed singleton_method_added
        to_s inspect
        to_str to_ary to_hash to_int to_io to_path to_regexp to_proc
        == eql? hash === <=> each coerce
        marshal_dump marshal_load _dump _load encode_with init_with
      ].flat_map { |name| [name, "self.#{name}"] }.to_set.freeze

      # Ruby calls these itself, so they never appear at a call site. They stay
      # definitions, so an exclusion naming one is not reported as stale.
      #
      def additional_used_names(source_files)
        matched = predicate_matcher_names(source_files)
        matched.empty? ? IMPLICIT_METHODS : IMPLICIT_METHODS | matched
      end

      # RSpec's predicate matchers call a method they never name: have_foo
      # calls has_foo?, and be_foo, be_a_foo and be_an_foo call foo? or foos?.
      #
      PREDICATE_MATCHER = /(?<![A-Za-z0-9_])(?:(have)_|be_(?:an?_)?)([A-Za-z0-9_]+)(?![A-Za-z0-9_?!])/

      def predicate_matcher_names(source_files)
        names = Set.new
        source_files.each_value do |lines|
          lines.each do |line|
            next unless line.include?("be_") || line.include?("have_")

            line.scan(PREDICATE_MATCHER) do |have, root|
              have ? names << "has_#{root}?" : names.merge(["#{root}?", "#{root}s?"])
            end
          end
        end
        names
      end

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

        known_used?(base, source)
      end
    end
  end
end
