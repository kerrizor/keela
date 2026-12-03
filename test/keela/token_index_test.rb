# frozen_string_literal: true

require "test_helper"

# Strategy#known_used? may only claim a usage that #usage_regex would find, so
# for random sources built from the fragments the lookarounds care about, every
# name the index accepts must also match #usage_regex.
#
# The converse is not required: a name the index misses goes to #used?. It is
# still measured below, so that an index which silently stops covering the
# common case shows up as a failure rather than as a slow run.
#
class TokenIndexTest < Minitest::Test
  FRAGMENTS = [
    "foo", "foo", "bar", "Foo", "FOO", "FOO_BAR", "BAR", "x", "X", "1", "_",
    "def ", "def self.", "self.", ".", ":", "::", "@", "@@", "?", "!", "=", "==", "=>", " =", " ", "  ",
    "\t", "\n", "(", ")", ",", "scope :", " scope :", "has_scope :", "attr_reader ", "attr_accessor ",
    "attr_writer ", "delegate ", "Delegate ", "\u00E9", "\u212A", "\u017F", "\u00DF"
  ].freeze

  NAMES = %w[foo foo? foo! bar Foo FOO FOO_BAR BAR x X fooFOO barfoo foo_bar 1 _ self.foo].freeze

  STRATEGIES = [
    Keela::Strategies::Methods, Keela::Strategies::Constants, Keela::Strategies::Scopes,
    Keela::Strategies::Attributes, Keela::Strategies::Delegations
  ].freeze

  def test_known_used_implies_usage_regex_match
    random = Random.new(20_261_203)
    covered = Hash.new(0)
    matched = Hash.new(0)

    STRATEGIES.each do |klass|
      3_000.times do
        text = Array.new(random.rand(1..12)) { FRAGMENTS.sample(random: random) }.join
        strategy = klass.new
        source = Keela::Source.new(text)
        strategy.prepare(source)

        NAMES.each do |name|
          regex_used = strategy.used?(name, source)
          matched[klass] += 1 if regex_used
          next unless strategy.known_used?(name, source)

          covered[klass] += 1
          assert regex_used, "#{klass}: known_used? claimed #{name.inspect} in #{text.inspect}, used? disagrees"
        end
      end
    end

    STRATEGIES.each do |klass|
      assert_operator covered[klass], :>, matched[klass] / 2,
        "#{klass}: the index covered only #{covered[klass]} of #{matched[klass]} usages"
    end
  end

  def test_methods_index_covers_calls_symbols_and_predicates
    strategy = Keela::Strategies::Methods.new
    source = Keela::Source.new("def foo\nend\nbar(:baz)\nqux?\nself.quux\n")
    strategy.prepare(source)

    %w[bar baz qux qux? quux self.quux].each { |name| assert strategy.known_used?(name, source), name }
    refute strategy.known_used?("foo", source), "a definition alone is not a usage"
    refute strategy.known_used?("foo=", source), "setters are left to used?"
  end

  def test_constants_index_ignores_assignments
    strategy = Keela::Strategies::Constants.new
    source = Keela::Source.new("MAX = 1\nLIMIT == 2\nOPTS => 3\n")
    strategy.prepare(source)

    refute strategy.known_used?("MAX", source)
    assert strategy.known_used?("LIMIT", source)
    assert strategy.known_used?("OPTS", source)
  end
end
