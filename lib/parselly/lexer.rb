# frozen_string_literal: true

require 'strscan'

module Parselly
  class Lexer
    Identifier = Struct.new(:value, :raw) do
      attr_accessor :position

      def to_s
        value
      end

      def ==(other)
        other.respond_to?(:value) ? value == other.value : value == other
      end
    end

    TokenValue = Struct.new(:value, :raw, :position, :quote, keyword_init: true) do
      def to_s
        value.to_s
      end

      def ==(other)
        other.respond_to?(:value) ? value == other.value : value == other
      end
    end

    Token = Struct.new(:type, :value, :position, keyword_init: true) do
      def [](index)
        to_ary[index]
      end

      def []=(index, new_value)
        case index
        when 0
          self.type = new_value
        when 1
          self.value = new_value
        when 2
          self.position = new_value
        else
          raise IndexError, "index #{index} outside of token"
        end
      end

      def first
        type
      end

      def last
        position
      end

      def to_ary
        [type, value, position]
      end

      alias to_a to_ary

      def ==(other)
        return super unless other.respond_to?(:to_ary)

        other_type, other_value, other_position = other.to_ary
        return false unless type == other_type
        return false unless value == other_value
        return position == other_position unless position.is_a?(Hash) && other_position.is_a?(Hash)

        other_position.all? { |key, expected| position[key] == expected }
      end
    end

    TOKENS = {
      # Namespace and column combinators
      '|' => :PIPE,
      '||' => :COLUMN,

      # Combinators
      '>' => :CHILD,
      '+' => :ADJACENT,
      '~' => :SIBLING,

      # Delimiters
      '[' => :LBRACKET,
      ']' => :RBRACKET,
      '(' => :LPAREN,
      ')' => :RPAREN,
      ':' => :COLON,
      ',' => :COMMA,
      '.' => :DOT,
      '#' => :HASH,
      '*' => :STAR,
      '=' => :EQUAL,
      '-' => :MINUS,

      # Attribute operators
      '~=' => :INCLUDES,
      '|=' => :DASHMATCH,
      '^=' => :PREFIXMATCH,
      '$=' => :SUFFIXMATCH,
      '*=' => :SUBSTRINGMATCH
    }.freeze

    OPERATOR_REGEX = Regexp.union(TOKENS.keys.sort_by(&:length).reverse).freeze
    WHITESPACE_REGEX = /[ \t\n\r\f]+/.freeze
    COMMENT_REGEX = %r{/\*[^*]*\*+(?:[^/*][^*]*\*+)*/}.freeze
    ESCAPE_SEQUENCE = /\\(?:[0-9a-fA-F]{1,6}[ \t\n\r\f]?|[^\n\r\f])/.freeze
    IDENTIFIER_REGEX = /
      (?:
        --
        |
        -?(?:[a-zA-Z_]|[^\x00-\x7F]|#{ESCAPE_SEQUENCE})
      )
      (?:[a-zA-Z0-9_-]|[^\x00-\x7F]|#{ESCAPE_SEQUENCE})*
    /x.freeze
    NUMBER_REGEX = /\d+(\.\d+)?/.freeze
    STRING_CONTENT = {
      '"' => /[^"\\\n]*(?:\\.[^"\\\n]*)*\\?/m,
      "'" => /[^'\\\n]*(?:\\.[^'\\\n]*)*\\?/m
    }.freeze
    CSS_ESCAPE_REGEX = /\\(?:([0-9a-fA-F]{1,6})[ \t\n]?|\n|(.))/.freeze
    REPLACEMENT_CHARACTER = "\uFFFD"

    attr_reader :line, :column

    def initialize(input)
      unless input.valid_encoding?
        raise_lexer_error('Invalid input encoding', { line: 1, column: 1, offset: 0 })
      end

      preprocessed_input, @offset_map = preprocess_input(input)
      @scanner = StringScanner.new(preprocessed_input)
      @line = 1
      @column = 1
      @tokens = []
    end

    def tokenize
      until @scanner.eos?
        skip_ignored
        break if @scanner.eos?

        start_position = current_position

        if (value = @scanner.scan(IDENTIFIER_REGEX))
          update_position(value)
          @tokens << build_token(:IDENT, Identifier.new(unescape_css(value), value), start_position)
        elsif (operator = @scanner.scan(OPERATOR_REGEX))
          @column += operator.length
          @tokens << build_token(TOKENS.fetch(operator), operator, start_position)
        elsif (token = scan_string)
          type, value = token
          @tokens << build_token(type, value, start_position)
        elsif (value = @scanner.scan(NUMBER_REGEX))
          @column += value.length
          @tokens << build_token(:NUMBER, value, start_position)
        else
          char = @scanner.getch
          raise_lexer_error("Unexpected character: #{char}", start_position)
        end
      end

      @tokens << build_token(false, nil, current_position)
      @tokens
    end

    private

    def preprocess_input(input)
      if (input.encoding == Encoding::UTF_8 || input.ascii_only?) && !input.match?(/[\r\f\0]/)
        return [input.dup, nil]
      end

      output = +''
      offset_map = { 0 => 0 }
      chars = input.each_char.to_a
      original_offset = 0
      index = 0

      while index < chars.length
        char = chars[index]
        original_start = original_offset
        original_offset += char.bytesize

        if char == "\r"
          if chars[index + 1] == "\n"
            index += 1
            original_offset += chars[index].bytesize
          end
          append_preprocessed(output, offset_map, "\n", original_start, original_offset)
        elsif char == "\f"
          append_preprocessed(output, offset_map, "\n", original_start, original_offset)
        elsif char == "\0" || surrogate_codepoint?(char)
          append_preprocessed(output, offset_map, REPLACEMENT_CHARACTER, original_start, original_offset)
        else
          append_preprocessed(output, offset_map, char, original_start, original_offset)
        end

        index += 1
      end

      offset_map[output.bytesize] = original_offset
      [output, offset_map]
    end

    def append_preprocessed(output, offset_map, value, original_start, original_end)
      offset_map[output.bytesize] = original_start
      output << value
      offset_map[output.bytesize] = original_end
    end

    def surrogate_codepoint?(char)
      char.ord.between?(0xD800, 0xDFFF)
    end

    def skip_ignored
      loop do
        if (text = @scanner.scan(WHITESPACE_REGEX) || @scanner.scan(COMMENT_REGEX))
          update_position(text)
        elsif @scanner.match?(%r{/\*})
          raise_lexer_error('Unterminated comment', current_position)
        else
          break
        end
      end
    end

    def scan_string
      quote = @scanner.scan(/["']/)
      return unless quote

      @column += 1
      raw = @scanner.scan(STRING_CONTENT.fetch(quote))
      update_position(raw)
      type = :STRING
      if @scanner.peek(1) == quote
        @scanner.getch
        @column += 1
      elsif !@scanner.eos?
        type = :BAD_STRING
      end

      [type, TokenValue.new(value: unescape_css(raw), raw: raw, quote: quote)]
    end

    def update_position(text)
      unless text.include?("\n")
        @column += text.length
        return
      end

      lines = text.split("\n", -1)
      @line += lines.length - 1
      @column = lines.last.length + 1
    end

    def current_position
      { line: @line, column: @column, offset: original_offset(@scanner.pos) }
    end

    def original_offset(preprocessed_offset)
      @offset_map ? @offset_map.fetch(preprocessed_offset) : preprocessed_offset
    end

    def build_token(type, value, position)
      position[:start_line] = position[:line]
      position[:start_column] = position[:column]
      position[:start_offset] = position[:offset]
      position[:end_line] = @line
      position[:end_column] = @column
      position[:end_offset] = original_offset(@scanner.pos)

      value.position = position if value.respond_to?(:position=)
      Token.new(type: type, value: value, position: position)
    end

    def unescape_css(value)
      return value.dup unless value.include?('\\')

      value.gsub(CSS_ESCAPE_REGEX) do
        hex = Regexp.last_match(1)
        hex ? decode_hex_escape(hex) : Regexp.last_match(2).to_s
      end
    end

    def decode_hex_escape(hex)
      codepoint = hex.to_i(16)
      return REPLACEMENT_CHARACTER if codepoint.zero? || codepoint > 0x10FFFF

      codepoint.chr(Encoding::UTF_8)
    rescue RangeError
      REPLACEMENT_CHARACTER
    end

    def raise_lexer_error(message, position)
      error = {
        message: "#{message} at #{position[:line]}:#{position[:column]} (offset #{position[:offset]})",
        line: position[:line],
        column: position[:column],
        offset: position[:offset]
      }

      if defined?(Parselly::LexError)
        raise Parselly::LexError, error
      end

      raise error[:message]
    end
  end
end
