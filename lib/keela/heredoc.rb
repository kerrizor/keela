# frozen_string_literal: true

module Keela
  # Finds heredoc bodies so definition scanning can skip text that is not Ruby.
  #
  module Heredoc
    # The lookbehind keeps shifts such as 1<<SHIFT and foo<<BAR out.
    OPENER = /(?<![\w)\]])<<([~-]?)(["'`]?)([A-Za-z_]\w*)\2/

    # +lines+ with every heredoc body line replaced by "\n", so line numbers
    # are kept. An opener whose terminator never appears is not a heredoc.
    #
    def self.blank_bodies(lines)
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
