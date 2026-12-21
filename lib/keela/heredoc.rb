# frozen_string_literal: true

require "prism"

module Keela
  # Finds heredoc and multi-line string bodies so definition scanning can skip
  # text that is not Ruby.
  #
  module Heredoc
    # The lookbehind keeps shifts such as 1<<SHIFT and foo<<BAR out.
    OPENER = /(?<![\w)\]])<<([~-]?)(["'`]?)([A-Za-z_]\w*)\2/

    LITERALS = [
      Prism::StringNode, Prism::InterpolatedStringNode,
      Prism::XStringNode, Prism::InterpolatedXStringNode,
      Prism::RegularExpressionNode, Prism::InterpolatedRegularExpressionNode
    ].freeze

    # +lines+ with every line that lies wholly inside a string, heredoc or
    # regex body replaced by "\n", so line numbers are kept. A file Prism
    # can't parse (HAML, ERB) gets the regex heredoc scan instead.
    #
    def self.blank_bodies(lines)
      CACHE[lines] ||= blank_bodies_uncached(lines)
    end

    # Every strategy passes the same shared line arrays, so each file is parsed
    # once per run. ponytail: never evicted, fine for a one-shot CLI process.
    #
    CACHE = {}.compare_by_identity

    def self.blank_bodies_uncached(lines)
      result = Prism.parse(lines.join)
      return blank_heredoc_bodies(lines) if result.failure?

      ranges = []
      collect_bodies(result.value, ranges)
      return lines if ranges.empty?

      offset = 0
      lines.map do |line|
        start = offset
        offset += line.bytesize
        ranges.any? { |range| range.cover?(start) && range.cover?(offset) } ? "\n" : line
      end
    end

    # Byte ranges from the start of each literal's content to its closing
    # delimiter. Prism offsets are bytes, hence bytesize above.
    #
    def self.collect_bodies(node, ranges)
      if LITERALS.include?(node.class) && node.closing_loc
        first = node.respond_to?(:content_loc) ? node.content_loc : node.parts.first&.location
        if first && first.start_line < node.closing_loc.start_line
          ranges << (first.start_offset..node.closing_loc.start_offset)
        end
      end

      node.compact_child_nodes.each { |child| collect_bodies(child, ranges) }
    end

    # An opener whose terminator never appears is not a heredoc.
    #
    def self.blank_heredoc_bodies(lines)
      result = lines.dup
      index = 0

      while index < result.length
        line = result[index]
        index += 1
        next if line.strip.start_with?("#")

        line.scan(OPENER) do |indent, _quote, id|
          terminator = (index...result.length).find do |i|
            indent.empty? ? result[i].chomp == id : result[i].strip == id
          end
          next unless terminator

          (index...terminator).each { |i| result[i] = "\n" }
          index = terminator + 1
        end
      end

      result
    end
  end
end
