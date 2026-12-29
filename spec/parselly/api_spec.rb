# frozen_string_literal: true

RSpec.describe Parselly do
  describe '.parse' do
    it 'parses a selector via module-level API' do
      ast = described_class.parse('div#main.content')

      expect(ast).not_to be_nil
      expect(ast).to respond_to(:type)
    end

    it 'returns partial AST and errors in tolerant mode' do
      result = described_class.parse('div >', tolerant: true)

      expect(result).to be_a(Parselly::ParseResult)
      expect(result.errors).not_to be_empty
      expect(result.errors.first).to include(:message, :line, :column, :offset)
      expect(result.ast).not_to be_nil
    end

    it 'supports keyword initialization for parse results' do
      result = Parselly::ParseResult.new(ast: :ast, errors: [])

      expect(result.ast).to eq(:ast)
      expect(result.errors).to eq([])
      expect(result.to_a).to eq([:ast, []])
      expect(result.deconstruct_keys([:ast])).to eq(ast: :ast)
    end

    it 'captures lexer errors in tolerant mode' do
      result = described_class.parse('div@class', tolerant: true)

      expect(result).to be_a(Parselly::ParseResult)
      expect(result.errors).not_to be_empty
      expect(result.errors.first).to include(:message, :line, :column, :offset)
      expect(result.ast).to be_nil
    end

    it 'handles invalid input encoding like other lexer errors' do
      input = "\xFF".b.force_encoding(Encoding::UTF_8)
      expect { described_class.parse(input) }.to raise_error(Parselly::LexError)

      result = described_class.parse(input, tolerant: true)
      expect(result.ast).to be_nil
      expect(result.first_error).to include(line: 1, column: 1, offset: 0)
    end

    it 'reports the original byte offset for an unterminated comment' do
      result = described_class.parse("あ\r\n/*", tolerant: true)
      expect(result.first_error).to include(line: 2, column: 1, offset: 5)
    end

    it 'stops at the first excess token before lexing later invalid input' do
      input = ".\0\r\n日本@"
      error = {
        message: 'Input exceeds max_tokens 2', line: 2, column: 1, offset: 4,
        end_line: 2, end_column: 3, end_offset: 10
      }

      expect { described_class.parse(input, max_tokens: 2) }.to raise_error(Parselly::ParseError) do |e|
        expect(e.error).to eq(error)
      end
      result = described_class.parse(input, max_tokens: 2, tolerant: true)
      expect(result.ast).to be_nil
      expect(result.errors).to eq([error])
    end

    it 'counts EOF against max_tokens after skipping trailing whitespace' do
      expect(described_class.parse("a\r\n", max_tokens: 2).to_selector).to eq('a')
      result = described_class.parse("a\r\n", max_tokens: 1, tolerant: true)
      expect(result.first_error).to include(line: 2, column: 1, offset: 3, end_offset: 3)
    end

    it 'reports unsupported encodings as lexer errors' do
      input = 'div'.encode(Encoding::UTF_16BE)
      expect { described_class.parse(input) }.to raise_error(Parselly::LexError)
      result = described_class.parse(input, tolerant: true)
      expect(result.first_error).to include(line: 1, column: 1, offset: 0)
    end

    it 'reports incompatible decoded escapes at the token that contains them' do
      input = '.é\1f60a '.encode(Encoding::ISO_8859_1)
      expect { described_class.parse(input) }.to raise_error(Parselly::LexError)
      result = described_class.parse(input, tolerant: true)
      expect(result.first_error).to include(line: 1, column: 2, offset: 1)
    end

    it 'normalizes non-string input errors' do
      expect { described_class.parse(nil) }.to raise_error(Parselly::ParseError, /Input must be a String/)

      result = described_class.parse(nil, tolerant: true)
      expect(result).to be_failure
      expect(result.ast).to be_nil
      expect(result.first_error).to include(message: 'Input must be a String', line: 1, column: 1, offset: 0)
    end
  end
end
