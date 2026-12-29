# frozen_string_literal: true

RSpec.describe Parselly do
  it 'keeps the selector grammar out of the application namespace' do
    expect(Object.const_defined?(:ATTRIBUTE_MODIFIERS, false)).to be(false)
    expect(Object.const_defined?(:NTH_PSEUDO_NAMES, false)).to be(false)
  end

  describe '.parse' do
    it 'parses a selector via module-level API' do
      ast = described_class.parse('div#main.content')

      expect(ast).not_to be_nil
      expect(ast).to respond_to(:type)
    end

    it 'parses standalone relative selector lists when requested' do
      source = '> img, + .next, ~ #last, || td, a span'
      ast = described_class.parse(source, relative: true)

      expect(ast.to_selector).to eq(source)
      expect(ast.specificities).to eq([[0, 0, 1], [0, 1, 0], [1, 0, 0], [0, 0, 1], [0, 0, 2]])
    end

    it 'keeps relative mode local to the requested parse and its outer list' do
      parser = Parselly::Parser.new
      expect(parser.parse('> a', relative: true).to_selector).to eq('> a')
      expect { parser.parse('> a') }.to raise_error(Parselly::SyntaxError)
      expect { parser.parse(':is(> a)', relative: true) }.to raise_error(Parselly::SyntaxError)
      expect { parser.parse(':nth-child(2n of > a)', relative: true) }.to raise_error(Parselly::SyntaxError)
    end

    it 'allows explicit and implicit nesting without adding implied nodes' do
      source = '&:hover, > img, .theme &, a&, &&'
      ast = described_class.parse(source, nesting: true)
      expect(ast.children.map { |child| source.byteslice(child.source_range) })
        .to eq(['&:hover', '> img', '.theme &', 'a&', '&&'])
      expect(ast.find_all(:nesting_selector).map(&:value)).to eq(['&'] * 5)
      expect(ast.combinators.map { |node| node[:type] }).to eq([:child_combinator, :descendant_combinator])
      expect(ast.type_names).to eq(%w[img a])
    end

    it 'keeps nesting opt-in and counts only source tokens and EOF' do
      parser = Parselly::Parser.new
      ast = parser.parse('&', nesting: true, max_tokens: 2, max_depth: 3)
      expect(ast.find_all(:nesting_selector).first.source_range).to eq(0...1)
      expect { parser.parse('&', nesting: true, max_tokens: 1) }.to raise_error(Parselly::ParseError, /max_tokens/)
      expect { parser.parse('&') }.to raise_error(Parselly::LexError)
      expect { parser.parse('&', relative: true) }.to raise_error(Parselly::LexError)
      expect { parser.parse('> img') }.to raise_error(Parselly::SyntaxError)
    end

    it 'uses original positions and limits for relative selectors' do
      ast = described_class.parse("\r\n>あ", relative: true, max_tokens: 3, max_length: 4, max_depth: 4)

      expect(ast.position).to include(line: 2, column: 1, offset: 2)
      expect { described_class.parse('>a', relative: true, max_tokens: 2) }
        .to raise_error(Parselly::ParseError, /max_tokens/)
    end

    it 'recovers relative entries and incomplete prefixes in tolerant mode' do
      result = described_class.parse('> あ, +, ~ a', relative: true, tolerant: true, freeze: true)
      expect(result.ast.to_selector).to eq('> あ, ~ a')
      expect(result.ast).to be_frozen
      expect(result.first_error).to include(offset: 8)

      partial = described_class.parse('> a +', relative: true, tolerant: true)
      expect(partial.ast.to_selector).to eq('> a')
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

    it 'locates lexical errors in the original bytes in both modes' do
      ["?", "/* bad\r\n木"].each do |invalid|
        source = "あ,\r\n#{invalid}"
        result = described_class.parse(source, tolerant: true)
        expect(result.first_error).to include(offset: 6, end_offset: source.bytesize)
        expect { described_class.parse(source) }.to raise_error(Parselly::LexError) do |error|
          expect(error.error).to eq(result.first_error)
          expect(source.byteslice(error.source_range)).to eq(invalid)
        end
      end
      expect(described_class.parse("/*\r\nx", tolerant: true).first_error).to include(end_line: 2, end_column: 2)
    end

    it 'distinguishes a zero-width syntax error from a missing range' do
      expect { described_class.parse('a >') }.to raise_error(Parselly::SyntaxError) do |error|
        expect(error.source_range).to eq(3...3)
      end
      expect { described_class.parse(nil) }.to raise_error(Parselly::ParseError) do |error|
        expect(error.source_range).to be_nil
      end
    end

    it 'tracks the end of unterminated comments when the token limit includes EOF' do
      input = "a, /* comment\r\n日本語"
      result = described_class.parse(input, tolerant: true, max_tokens: 3)
      expect(result.first_error).to include(line: 2, column: 4, offset: input.bytesize)
      expect(result.first_error[:message]).to include('max_tokens')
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
