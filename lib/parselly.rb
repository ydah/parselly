# frozen_string_literal: true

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

    def source_range
      error[:offset]...error[:end_offset] if error[:offset] && error[:end_offset]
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

  SIMPLE_IDENTIFIER = /\A[a-zA-Z_][\w-]*\z/.freeze
  private_constant :SIMPLE_IDENTIFIER

  def sanitize(selector)
    return selector.dup if SIMPLE_IDENTIFIER.match?(selector)

    selector.gsub(/\A-\z|\A\d|(?<=\A-)\d|[\x00-\x7F&&[^\w-]]/) do |char|
      case char
      when "\0" then "\uFFFD"
      when /[0-9\x01-\x1F\x7F]/ then escaped_hex(char)
      else "\\#{char}"
      end
    end
  end

  def escaped_hex(char)
    "\\#{char.ord.to_s(16)} "
  end

  module_function :parse, :sanitize, :escaped_hex
end
