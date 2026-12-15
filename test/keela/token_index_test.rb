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
    "\t", "\r", "\n", "\u00A0", "(", ")", ",",
    "scope :", " scope :", "\tscope :", "has_scope :",
    "attr_reader ", "attr_reader\t", "attr_accessor ", "attr_accessor\t", "attr_writer ", "attr_writer\t",
    "delegate ", "delegate\t", "Delegate ",
    "\u00E9", "\u212A", "\u017F", "\u00DF"
  ].freeze

  NAMES = %w[foo foo? foo! bar Foo FOO FOO_BAR BAR x X fooFOO barfoo foo_bar 1 _ self.foo foo= self.foo= x= _= bar= FOO= 1=].freeze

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
    refute strategy.known_used?("foo=", source), "a definition alone is not a setter usage"

    class_method_only = Keela::Source.new("def self.foo\nend\n")
    strategy.prepare(class_method_only)
    refute strategy.known_used?("foo", class_method_only), "def self.foo alone is not a usage"
    refute strategy.known_used?("self.foo", class_method_only), "def self.foo alone is not a usage"
  end

  def test_methods_index_covers_setters
    strategy = Keela::Strategies::Methods.new

    ["obj.bar = 1\n", "bar(1)\n", "bar?\n", "bar!\n", "self.bar = 1\n"].each do |text|
      source = Keela::Source.new(text)
      strategy.prepare(source)

      %w[bar= self.bar=].each do |name|
        assert strategy.used?(name, source), "used? should find #{name} in #{text.inspect}"
        assert strategy.known_used?(name, source), "known_used? should find #{name} in #{text.inspect}"
      end
    end
  end

  def test_methods_index_ignores_setter_definitions
    strategy = Keela::Strategies::Methods.new

    ["def foo=\nend\n", "def self.foo=\nend\n"].each do |text|
      source = Keela::Source.new(text)
      strategy.prepare(source)

      %w[foo= self.foo=].each do |name|
        refute strategy.used?(name, source), "#{text.inspect} alone is not a usage of #{name}"
        refute strategy.known_used?(name, source), "#{text.inspect} alone is not a usage of #{name}"
      end
    end
  end

  # The token "foo" is taken at the end of the source, but the setter regexp
  # needs a character after it.
  def test_methods_index_leaves_setter_at_end_of_source_to_used
    strategy = Keela::Strategies::Methods.new
    source = Keela::Source.new("foo")
    strategy.prepare(source)

    refute strategy.used?("foo=", source)
    refute strategy.known_used?("foo=", source)
  end

  def test_methods_index_leaves_operator_setters_to_used
    strategy = Keela::Strategies::Methods.new
    source = Keela::Source.new("a[1] = 2\na == b\n")
    strategy.prepare(source)

    %w[[]= ==].each { |name| refute strategy.known_used?(name, source), name }
    assert strategy.used?("==", source), "used? finds what the index leaves to it"
  end

  def test_constants_index_ignores_assignments
    strategy = Keela::Strategies::Constants.new
    source = Keela::Source.new("MAX = 1\nLIMIT == 2\nOPTS => 3\n")
    strategy.prepare(source)

    refute strategy.known_used?("MAX", source)
    assert strategy.known_used?("LIMIT", source)
    assert strategy.known_used?("OPTS", source)
  end

  def test_scopes_index_distinguishes_definitions_from_has_scope
    strategy = Keela::Strategies::Scopes.new
    source = Keela::Source.new("  scope :inactive, -> {}\nhas_scope :active\nUser.published\n")
    strategy.prepare(source)

    refute strategy.known_used?("inactive", source), "an indented scope definition is not a usage"
    assert strategy.known_used?("active", source), "has_scope :active counts as a usage"
    assert strategy.known_used?("published", source)
  end

  def test_attributes_index_covers_bare_and_ivar_references
    strategy = Keela::Strategies::Attributes.new

    unused_source = Keela::Source.new("attr_reader :name\nusername = 1\n")
    strategy.prepare(unused_source)
    refute strategy.known_used?("name", unused_source), "attr_reader :name and username are not usages of name"

    used_source = Keela::Source.new("attr_reader :name\n@name\nobj.role\n")
    strategy.prepare(used_source)
    assert strategy.known_used?("name", used_source), "@name counts as a usage"
    assert strategy.known_used?("role", used_source)
  end
end
