# frozen_string_literal: true

require 'strscan'
require 'set'

module Parselly
  class ParseResult
    attr_accessor :ast, :errors

    def initialize(ast = nil, errors = nil, **keywords)
      @ast = keywords.fetch(:ast, ast)
      @errors = keywords.fetch(:errors, errors || [])
    end

    def success?
      errors.empty? && !ast.nil?
    end

    def failure?
      !success?
    end

    def empty?
      ast.nil?
    end

    def first_error
      errors.first
    end

    def to_a
      [ast, errors]
    end

    def deconstruct
      to_a
    end

    def deconstruct_keys(keys)
      hash = { ast: ast, errors: errors }
      return hash if keys.nil?

      keys.each_with_object({}) { |key, result| result[key] = hash[key] if hash.key?(key) }
    end
  end

  class ParseError < StandardError
    attr_reader :error

    def initialize(error)
      @error = error
      super(error[:message])
    end
  end

  class LexError < ParseError; end
  class SyntaxError < ParseError; end
end

require_relative 'parselly/lexer'
require_relative 'parselly/node'
require_relative 'parselly/parser'
require_relative 'parselly/version'

module Parselly
  def parse(selector, **options)
    Parser.new.parse(selector, **options)
  end

  def sanitize(selector)
    return selector.dup if selector.match?(/\A[a-zA-Z_][\w-]*\z/)

    scanner = StringScanner.new(selector)
    result = +''

    # Special case: if the selector is of length 1 and
    # the first character is `-`
    return "\\#{selector}" if selector.length == 1 && scanner.peek(1) == '-'

    until scanner.eos?
      # NULL character (U+0000)
      if scanner.scan(/\0/)
        result << "\uFFFD"
      # Control characters (U+0001 to U+001F, U+007F)
      elsif scanner.scan(/[\x01-\x1F\x7F]/)
        result << escaped_hex(scanner.matched)
      # First character is a digit (U+0030 to U+0039)
      elsif scanner.pos.zero? && scanner.scan(/\d/)
        result << escaped_hex(scanner.matched)
      # Second character is a digit and first is `-`
      elsif scanner.pos == 1 && scanner.string.start_with?('-') && scanner.scan(/\d/)
        result << escaped_hex(scanner.matched)
      # Alphanumeric characters, `-`, `_`
      elsif scanner.scan(/[a-zA-Z0-9\-_]/)
        result << scanner.matched
      # Non-ASCII characters are valid CSS identifier characters.
      elsif scanner.scan(/[^\x00-\x7F]/)
        result << scanner.matched
      # Any other characters, escape them
      elsif scanner.scan(/./)
        result << "\\#{scanner.matched}"
      end
    end

    result
  end

  def escaped_hex(char)
    "\\#{char.ord.to_s(16)} "
  end

  module_function :parse, :sanitize, :escaped_hex
end
