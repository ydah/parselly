# frozen_string_literal: true

require 'strscan'
require_relative 'token_position'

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

    SINGLE_BYTE_TOKENS = TOKENS.keys.group_by(&:ord).each_with_object([]) do |(byte, names), types|
      next unless names.size == 1 && names.first.bytesize == 1 && names.first != '-'

      types[byte] = TOKENS.fetch(names.first)
    end.freeze
    OPERATOR_REGEX = Regexp.union(TOKENS.keys.sort_by(&:length).reverse).freeze
    WHITESPACE_REGEX = /[ \t\n\r\f]+/.freeze
    COMMENT_REGEX = %r{/\*[^*]*\*+(?:[^/*][^*]*\*+)*/}.freeze
    IGNORED_REGEX = Regexp.union(WHITESPACE_REGEX, COMMENT_REGEX).freeze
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

    def initialize(input, max_tokens: nil, compact_positions: false, nesting: false)
      @nesting = nesting
      @compact_positions = compact_positions
      unless input.valid_encoding?
        raise_lexer_error('Invalid input encoding', { line: 1, column: 1, offset: 0 })
      end

      @scanner = StringScanner.new(preprocess_input(input))
      @max_tokens = max_tokens
      @line = 1
      @column = 1
      @tokens = []
    end

    def tokenize(tolerant: false)
      until @scanner.eos?
        skip_ignored
        break if @scanner.eos?

        @tokens << scan_token(tolerant)
      end

      @tokens << build_token(false, nil, @line, @column, original_offset(@scanner.pos))
      @tokens
    end

    private

    def scan_token(tolerant)
      line = @line
      column = @column
      offset = original_offset(@scanner.pos)

      if (type = SINGLE_BYTE_TOKENS[@scanner.string.getbyte(@scanner.pos)])
        value = @scanner.get_byte
        @column += 1
      elsif (raw = @scanner.scan(IDENTIFIER_REGEX))
        update_position(raw)
        type = :IDENT
        value = Identifier.new(unescape_css(raw), raw)
      elsif (value = @scanner.scan(OPERATOR_REGEX))
        @column += value.length
        type = TOKENS.fetch(value)
      elsif (quote = @scanner.scan(/["']/))
        @column += 1
        raw = @scanner.scan(STRING_CONTENT.fetch(quote))
        update_position(raw)
        type = :STRING
        if @scanner.skip(/["']/)
          @column += 1
        elsif !@scanner.eos?
          type = :BAD_STRING
        end
        value = TokenValue.new(value: unescape_css(raw), raw: raw, quote: quote)
      elsif (value = @scanner.scan(NUMBER_REGEX))
        @column += value.length
        type = :NUMBER
      elsif @nesting && (value = @scanner.scan(/&/))
        @column += 1
        type = :AMPERSAND
      else
        type = :INVALID
        value = scan_invalid(tolerant, { line: line, column: column, offset: offset })
      end

      build_token(type, value, line, column, offset)
    rescue Encoding::CompatibilityError
      raise_lexer_error('Incompatible input encoding', { line: line, column: column, offset: offset })
    end

    def scan_invalid(tolerant, position)
      if @scanner.match?(%r{/\*})
        message = 'Unterminated comment'
        update_position(@scanner.rest)
        @scanner.terminate
      else
        message = "Unexpected character: #{@scanner.getch}"
        @column += 1
      end
      raise_lexer_error(message, position) unless tolerant

      lexer_error(message, position)
    end

    def preprocess_input(input)
      return input.dup unless input.match?(/[\r\f\0]/)

      scanner = StringScanner.new(input)
      output = +''
      @offset_changes = []
      @offset_delta = 0
      previous_delta = 0
      while (text = scanner.scan_until(/\r\n?|[\f\0]/))
        replacement = text.end_with?("\0") ? REPLACEMENT_CHARACTER : "\n"
        output << text.chop! << replacement
        delta = scanner.pos - output.bytesize
        next if delta == previous_delta

        @offset_changes << output.bytesize << delta
        previous_delta = delta
      end
      output << scanner.rest
    rescue Encoding::CompatibilityError
      raise_lexer_error('Incompatible input encoding', { line: 1, column: 1, offset: 0 })
    end

    def skip_ignored
      while (text = @scanner.scan(IGNORED_REGEX))
        update_position(text)
      end
    end

    def update_position(text)
      if (last_newline = text.rindex("\n"))
        @line += text.count("\n")
        @column = text.length - last_newline
      else
        @column += text.length
      end
    end

    def original_offset(offset)
      return offset unless @offset_changes

      while (change = @offset_changes.first) && change <= offset
        @offset_changes.shift
        @offset_delta = @offset_changes.shift
      end
      offset + @offset_delta
    end

    def build_token(type, value, line, column, offset)
      end_offset = original_offset(@scanner.pos)
      position = if @compact_positions
                   TokenPosition.new(line, column, offset, @line, @column, end_offset).freeze
                 else
                   TokenPosition.expand(line, column, offset, @line, @column, end_offset)
                 end

      if @max_tokens && @tokens.size >= @max_tokens
        message = "Input exceeds max_tokens #{@max_tokens}"
        raise message unless defined?(Parselly::ParseError)

        range = position.to_h.slice(:line, :column, :offset, :end_line, :end_column, :end_offset)
        raise Parselly::ParseError, { message: message }.merge(range)
      end

      value.position = position if value.respond_to?(:position=)
      token = Token.new
      token.type = type
      token.value = value
      token.position = position
      token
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

    def lexer_error(message, position)
      error = position.merge(message: "#{message} at #{position[:line]}:#{position[:column]} (offset #{position[:offset]})")
      if @scanner
        error[:end_line] = @line
        error[:end_column] = @column
        error[:end_offset] = original_offset(@scanner.pos)
      end
      error
    end

    def raise_lexer_error(message, position)
      error = lexer_error(message, position)
      if defined?(Parselly::LexError)
        raise Parselly::LexError, error
      end

      raise error[:message]
    end
  end
end
