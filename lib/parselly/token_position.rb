# frozen_string_literal: true

module Parselly
  TokenPosition = Struct.new(:line, :column, :offset, :end_line, :end_column, :end_offset) do
    def self.expand(line, column, offset, end_line, end_column, end_offset)
      { line: line, column: column, offset: offset,
        start_line: line, start_column: column, start_offset: offset,
        end_line: end_line, end_column: end_column, end_offset: end_offset }
    end

    def to_h
      self.class.expand(line, column, offset, end_line, end_column, end_offset)
    end
  end
  private_constant :TokenPosition
end
