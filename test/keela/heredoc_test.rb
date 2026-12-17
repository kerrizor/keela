# frozen_string_literal: true

require "test_helper"

class HeredocTest < Minitest::Test
  def blank(source)
    Keela::Heredoc.blank_bodies(source.lines)
  end

  def test_blanks_squiggly_heredoc_body_and_keeps_line_count
    lines = blank(<<~RUBY)
      execute(<<~SQL.squish)
        ENGINE = ReplacingMergeTree(applied_at)
      SQL
      AFTER = 1
    RUBY

    assert_equal ["execute(<<~SQL.squish)\n", "\n", "SQL\n", "AFTER = 1\n"], lines
  end

  def test_blanks_every_heredoc_form
    ["<<~ID", "<<-ID", "<<ID", "<<~'ID'", "<<~\"ID\"", "<<-'ID'"].each do |opener|
      lines = blank("x = #{opener}\nINSIDE = 1\nID\nOUTSIDE = 2\n")

      assert_equal ["x = #{opener}\n", "\n", "ID\n", "OUTSIDE = 2\n"], lines, opener
    end
  end

  def test_indented_terminator_ends_squiggly_and_dash_heredocs
    lines = blank("  foo(<<-SQL)\n    INSIDE = 1\n    SQL\n  OUTSIDE = 2\n")

    assert_equal "  OUTSIDE = 2\n", lines.last
    assert_equal "\n", lines[1]
  end

  def test_bare_heredoc_needs_terminator_at_column_zero
    lines = blank("x = <<ID\n  ID\nINSIDE = 1\nID\nOUTSIDE = 2\n")

    assert_equal ["x = <<ID\n", "\n", "\n", "ID\n", "OUTSIDE = 2\n"], lines
  end

  def test_two_heredocs_on_one_line
    lines = blank("foo(<<~A, <<~B)\n  ONE = 1\nA\n  TWO = 2\nB\nTHREE = 3\n")

    assert_equal ["foo(<<~A, <<~B)\n", "\n", "A\n", "\n", "B\n", "THREE = 3\n"], lines
  end

  def test_leaves_lines_alone_when_terminator_is_missing
    source = "class << self\nX = 1 <<FOO\nBAR = 2\n"

    assert_equal source.lines, blank(source)
  end

  def test_ignores_shift_operators
    source = "MASK = 1<<SHIFT\nitems << CONST\nSHIFT\n"

    assert_equal source.lines, blank(source)
  end

  def test_ignores_openers_in_comments
    source = "# use <<~SQL here\nREAL = 1\nSQL\n"

    assert_equal source.lines, blank(source)
  end
end
