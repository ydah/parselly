# frozen_string_literal: true

RSpec.describe Parselly::Parser do
  let(:parser) { described_class.new }

  def find_all(node, type)
    node.each.select { |child| child.type == type }
  end

  describe 'descendant combinator handling' do
    it 'uses actual whitespace instead of adjacent token guesses' do
      compact = parser.parse('div.foo')
      spaced = parser.parse('div .foo')

      expect(find_all(compact, :descendant_combinator)).to be_empty
      expect(find_all(spaced, :descendant_combinator).size).to eq(1)
      expect(compact.to_selector).to eq('div.foo')
      expect(spaced.to_selector).to eq('div .foo')
    end

    it 'distinguishes compound pseudo selectors from descendant pseudo selectors' do
      compact = parser.parse('a:hover')
      spaced = parser.parse('a :hover')

      expect(find_all(compact, :descendant_combinator)).to be_empty
      expect(find_all(spaced, :descendant_combinator).size).to eq(1)
      expect(compact.to_selector).to eq('a:hover')
      expect(spaced.to_selector).to eq('a :hover')
    end

    it 'treats comments as descendant-separating ignored input' do
      ast = parser.parse('div/*x*/.foo')

      expect(find_all(ast, :descendant_combinator).size).to eq(1)
      expect(ast.to_selector).to eq('div .foo')
    end

    it 'distinguishes a namespaced type from a descendant in the empty namespace' do
      ast = parser.parse('a|b, a |b, svg|* |*, [foo] |c')
      expect(ast.to_selector).to eq('a|b, a |b, svg|* |*, [foo] |c')
      expect(ast.specificities).to eq([[0, 0, 1], [0, 0, 2], [0, 0, 0], [0, 1, 1]])
    end

    it 'rejects spaces within names and before function parentheses' do
      invalid = ['a. x', '# id', ': hover', ': :after', ':: before', ':is (.x)', ':lang (ja)',
                 ':nth-child (odd)', 'svg| a', 'a | b', '[x |id]', '[x| id]', '[* |title]']
      invalid.each do |selector|
        expect { parser.parse(selector) }.to raise_error(Parselly::SyntaxError), selector
      end
      result = parser.parse('a, . bad, :is (.x), |b', tolerant: true)
      expect(result.ast.to_selector).to eq('a, |b')
      expect(result.errors.map { |e| e[:offset] }).to eq([5, 14])
    end
  end

  describe 'nesting selectors' do
    it 'distinguishes adjacent, descendant and escaped ampersands' do
      input = "&.x &\r\n.\\&"
      ast = parser.parse(input, nesting: true)
      expect(ast.find_all(:nesting_selector).map(&:source_range)).to eq([0...1, 4...5])
      expect(ast.find_all(:descendant_combinator).map { |node| input.byteslice(node.source_range) })
        .to eq([' ', "\r\n"])
      expect(ast.classes).to eq(['x', '&'])
    end

    it 'allows nesting inside selector arguments and preserves each function grammar' do
      source = ':is(&, a):has(> &):nth-child(2n of &.active)'
      expect(parser.parse(source, nesting: true).find_all(:nesting_selector).size).to eq(3)
      ['&div', '&-suffix', '&*', '.&', '#&', '[x=&]', ':lang(&)', ':is(> &)', ':nth-child(&)'].each do |input|
        expect { parser.parse(input, nesting: true) }.to raise_error(Parselly::SyntaxError), input
      end
    end

    it 'keeps valid nested entries and complete prefixes during recovery' do
      source = '&:hover, &div, + &'
      result = parser.parse(source, nesting: true, tolerant: true, freeze: true)
      expect(result.errors.map { |error| error[:offset] }).to eq([source.index('div')])
      expect(result.ast.children.map { |child| source.byteslice(child.source_range) }).to eq(['&:hover', '+ &'])
      expect(result.ast).to be_frozen
      expect(parser.parse('& >', nesting: true, tolerant: true).ast.source_range).to eq(0...1)
    end
  end

  describe 'source positions' do
    it 'stores start positions for reduced nodes' do
      ast = parser.parse('input[type="text"]')
      attribute = find_all(ast, :attribute_selector).first
      value = find_all(ast, :value).first

      expect(ast.position).to include(line: 1, column: 1, offset: 0)
      expect(attribute.position).to include(line: 1, column: 6, offset: 5)
      expect(attribute.position).to include(start_offset: 5, end_offset: 6)
      expect(value.position).to include(line: 1, column: 12, offset: 11)
      expect(value.position).to include(start_offset: 11, end_offset: 17)
    end

    it 'slices complete nodes out of original selector bytes' do
      input = "  svg|木#id.\\31 類[*|href^='あ' i]\r\n/* gap */ |*:hover::before  "
      ast = parser.parse(input, freeze: true)
      slices = ast.each.map { |node| input.byteslice(node.source_range) }

      expect(slices).to eq([
        input.strip, input.strip, "svg|木#id.\\31 類[*|href^='あ' i]", 'svg|木', '#id', '.\31 類',
        "[*|href^='あ' i]", '*|href', '^=', "'あ'", "\r\n/* gap */ ", '|*:hover::before', '|*', ':hover', '::before'
      ])
      copy = ast.deep_dup
      copy.find_all(:class_selector).first.value = 'new'
      expect(copy.map(&:source_range)).to eq(ast.map(&:source_range))
      copy.children.clear
      expect(copy.source_range).to eq(ast.source_range)
    end

    it 'retains function delimiters, relative selectors and the original child index' do
      input = "> a:nth-child(+2n - 1 of b, .c), + x:lang(ja, 'en')::part(icon label)"
      ast = parser.parse(input, relative: true)
      slices = ->(type) { ast.find_all(type).map { |node| input.byteslice(node.source_range) } }

      expect(ast.source_range).to eq(0...input.bytesize)
      expect(slices.call(:selector)).to eq(["> a:nth-child(+2n - 1 of b, .c)", "+ x:lang(ja, 'en')::part(icon label)"])
      expect(slices.call(:pseudo_function)).to eq([':nth-child(+2n - 1 of b, .c)', ":lang(ja, 'en')"])
      expect(slices.call(:nth_selector_argument)).to eq(['+2n - 1 of b, .c'])
      expect(slices.call(:an_plus_b)).to eq(['+2n - 1'])
      expect(slices.call(:pseudo_element_function)).to eq(['::part(icon label)'])
      expect(slices.call(:argument)).to eq(['ja', "'en'", 'icon', 'label'])
    end

    it 'bounds recovered lists and prefixes by the surviving selectors' do
      input = '??, .木, [x=], [a], div >'
      ast = parser.parse(input, tolerant: true).ast
      expect(input.byteslice(ast.source_range)).to eq('.木, [x=], [a]')
      expect(ast.children.map { |child| input.byteslice(child.source_range) }).to eq(['.木', '[a]'])
      prefix = '  a:has(> img) > '
      partial = parser.parse(prefix, tolerant: true).ast
      expect(prefix.byteslice(partial.source_range)).to eq('a:has(> img)')
    end

    it 'raises Parselly::SyntaxError in strict mode' do
      expect { parser.parse('div >') }.to raise_error(Parselly::SyntaxError)
    end

    it 'adds position ranges to parse errors when available' do
      begin
        parser.parse('div >')
      rescue Parselly::SyntaxError => e
        expect(e.error).to include(:end_line, :end_column, :end_offset)
      end
    end
  end

  describe 'CSS syntax coverage' do
    it 'recognizes leading hyphens in identifiers without swallowing numeric signs' do
      selector = '-widget.-active#--main[data-mode=--dark]:-vendor-state'
      ast = parser.parse(selector)

      expect(ast.type_names).to eq(['-widget'])
      expect(ast.classes).to eq(['-active'])
      expect(ast.ids).to eq(['--main'])
      expect(ast.attributes.first[:value]).to eq('--dark')
      expect(ast.to_selector(mode: :preserve)).to eq(selector)
      expect(parser.parse(':nth-child(-2n+1)').to_selector).to eq(':nth-child(-2n+1)')
      expect { parser.parse('.-1') }.to raise_error(Parselly::SyntaxError)
    end

    it 'decodes backslashes once and keeps the original escapes' do
      selector = ".\\5c a.\\\\31[data-path=\"C:\\\\123\"]"
      ast = parser.parse(selector)

      expect(ast.classes).to eq(["\\a", "\\31"])
      expect(ast.attributes.first[:value]).to eq("C:\\123")
      expect(ast.to_selector(mode: :preserve)).to eq(selector)
      expect(parser.parse(ast.to_selector).classes).to eq(ast.classes)
    end

    it 'round-trips both quote styles in attributes and pseudo-function arguments' do
      selector = %q([title="it's"][data-x='say "hi"']:lang('a\'b'))
      ast = parser.parse(selector)

      expect(ast.attributes.map { |attr| attr[:value] }).to eq(["it's", 'say "hi"'])
      expect(ast.to_selector(mode: :preserve)).to eq(selector)
      expect(parser.parse(ast.to_selector).find_all(:argument).first.value).to eq("a'b")
    end

    it 'handles CSS identifier escapes and unicode identifiers' do
      ast = parser.parse('.\\31 23.caf\\e9.日本語')

      expect(ast.classes).to eq(['123', 'café', '日本語'])
      expect(find_all(ast, :descendant_combinator)).to be_empty
      expect(ast.to_selector).to eq('.\\31 23.café.日本語')
      expect(ast.to_selector(mode: :preserve)).to eq('.\\31 23.caf\\e9.日本語')
    end

    it 'supports attribute modifiers and numeric attribute values' do
      flagged = parser.parse('[type="A" i]')
      sensitive = parser.parse('[type="A" s]')
      numeric = parser.parse('[data-id=123]')

      expect(flagged.attribute_selectors.first).to include(
        name: 'type',
        value: 'A',
        quote: '"',
        modifier: 'i'
      )
      expect(sensitive.attribute_selectors.first).to include(
        name: 'type',
        value: 'A',
        modifier: 's'
      )
      expect(flagged.to_selector(mode: :preserve)).to eq('[type="A" i]')
      expect(numeric.attributes).to eq([{ name: 'data-id', operator: '=', value: '123' }])
      expect { parser.parse('[type="A" q]') }.to raise_error(Parselly::SyntaxError, /invalid attribute modifier/)
    end

    it 'supports namespaced type, universal, and attribute selectors' do
      ast = parser.parse('svg|a[*|href]')

      expect(ast.type_selectors.first).to include(name: 'a', namespace: 'svg')
      expect(ast.attribute_selectors.first).to include(name: 'href', namespace: '*')
      expect(ast.to_selector(mode: :preserve)).to eq('svg|a[*|href]')
    end

    it 'keeps unquoted values and their modifiers in the same attribute' do
      ast = parser.parse("[type=text i][data-count=12 S] [svg|href^=foo\nI]")
      expect(ast.attribute_selectors.map { |a| a.values_at(:value, :modifier) })
        .to eq([%w[text i], %w[12 s], %w[foo i]])
      expect(ast.to_selector).to eq('[type="text" i][data-count="12" s] [svg|href^="foo" i]')
      expect(parser.parse(':nth-child(2n of [x=a i])').to_selector).to eq(':nth-child(2n of [x="a" i])')
      expect { parser.parse('[type=text q]') }.to raise_error(Parselly::SyntaxError, /invalid attribute modifier/)
      expect { parser.parse('[count=12i]') }.to raise_error(Parselly::SyntaxError)
    end

    it 'parses language ranges as arguments, preserving quotes and escapes' do
      selector = %q(p:LANG(en, "*-Latn", 'ja', \*-CH, fr\2d CA))
      ast = parser.parse(selector)
      arguments = ast.find_all(:pseudo_function).first.children

      expect(arguments.map(&:type).uniq).to eq([:argument])
      expect(arguments.map(&:value)).to eq(%w[en *-Latn ja *-CH fr-CA])
      expect(arguments.map(&:quote)).to eq([nil, '"', "'", nil, nil])
      expect(arguments.last.raw_value).to eq('fr\2d CA')
      expect(arguments.first.position).to include(offset: 7, end_offset: 9)
      expect(ast.type_names).to eq(['p'])
      expect(ast.specificity).to eq([0, 1, 1])
      expect(ast.to_selector(mode: :preserve)).to eq(selector)
      expect(ast.to_selector).to eq(%q(p:LANG(en, "*-Latn", 'ja', \*-CH, fr-CA)))
      expect(parser.parse(ast.to_selector).find_all(:argument).map(&:value)).to eq(arguments.map(&:value))
    end

    it 'recognizes language ranges only inside the lang pseudo-class' do
      ast = parser.parse(%q(:is(:lang(en), :lang("")), lang::lang(.item)))

      expect(ast.find_all(:argument).map(&:value)).to eq(['en', ''])
      expect(ast.type_names).to eq(['lang'])
      expect(ast.classes).to eq(['item'])
    end

    it 'rejects missing language ranges and non-language tokens' do
      ['', 'en,', ',ja', 'en,,fr', '*', '42', '.en', 'en fr', 'en, #fr'].each do |arg|
        expect { parser.parse(":lang(#{arg})") }.to raise_error(Parselly::SyntaxError), arg
      end
    end

    it 'keeps direction, state and part names out of selector extraction' do
      source = %q(button:DIR(rtl):state(is\2d open)::P\41 RT(i\63 on label))
      ast = parser.parse(source)
      args = ast.find_all(:argument)

      expect(ast.type_names).to eq(['button'])
      expect(ast.combinators).to be_empty
      expect(ast.specificity).to eq([0, 2, 2])
      expect(args.map(&:value)).to eq(%w[rtl is-open icon label])
      expect(args.last.position).to include(offset: source.index('label'))
      expect(ast.find_all(:pseudo_element_function).first.children).to eq(args.last(2))
      expect(ast.to_selector(mode: :preserve)).to eq(source)
      expect(ast.to_selector).to eq('button:DIR(rtl):state(is-open)::PART(icon label)')
      expect(parser.parse(ast.to_selector).find_all(:argument).map(&:value)).to eq(args.map(&:value))
    end

    it 'selects identifier grammar only for the matching pseudo prefix' do
      ast = parser.parse(':is(p:dir(auto), a:STATE(on)), x::dir(.a), :part(.b), ::state(.c)')
      expect(ast.find_all(:argument).map(&:value)).to eq(%w[auto on])
      expect(ast.classes).to eq(%w[a b c])
      expect(ast.type_names).to eq(%w[p a x])
    end

    it 'rejects non-identifiers and wrong separators in identifier functions' do
      invalid = [':dir()', ':dir(ltr rtl)', ':dir("rtl")', ':dir (rtl)', ':state(on, off)', ':state(.x)',
                 '::part(42)', '::part(a, b)', '::part(#id)', '::part (x)', '::part(a > b)']
      invalid.each do |selector|
        expect { parser.parse(selector) }.to raise_error(Parselly::SyntaxError), selector
      end
      result = parser.parse('a, :dir(a b), ::part(icon, label), x:state(active)', tolerant: true)
      expect(result.ast.to_selector).to eq('a, x:state(active)')
      expect(result.errors.map { |error| error[:offset] }).to eq([10, 25])
    end

    it 'separates highlight names and active transition types from element names' do
      source = %q(p::h\69 ghlight( 検索 ), :is(a:ACTIVE-VIEW-TRANSITION-TYPE(sl\69 de, fade)), ::highlight(\*))
      ast = parser.parse(source)
      arguments = ast.find_all(:argument)
      expect(ast.type_names).to eq(%w[p a])
      expect(arguments.map(&:value)).to eq(%w[検索 slide fade *])
      expect(arguments.map { |arg| source.byteslice(arg.source_range) }).to eq(['検索', 'sl\69 de', 'fade', '\*'])
      expect(arguments.map(&:raw_value)).to eq(['検索', 'sl\69 de', 'fade', '\*'])
    end

    it 'keeps transition classes adjacent to their optional name or wildcard' do
      source = %q(main.card::view-transition-group(product.name.\61 ctive), ::view-transition-image-pair(.first), ) \
               '::view-transition-old(*.old), ::VIEW-TRANSITION-NEW(title), ::view-transition-group-children(*)'
      ast = parser.parse(source)
      arguments = ast.find_all(:argument)
      expect(ast.type_names).to eq(['main'])
      expect(ast.classes).to eq(['card'])
      expect(arguments.map(&:value)).to eq(%w[product name active first old title])
      expect(arguments.map(&:prefix)).to eq([nil, '.', '.', '.', '.', nil])
      expect(arguments.map { |arg| source.byteslice(arg.source_range) })
        .to eq(['product', '.name', '.\61 ctive', '.first', '.old', 'title'])
      expect(ast.find_all(:wildcard_argument).map(&:value)).to eq(%w[* *])
    end

    it 'distinguishes wildcard arguments from universal selectors and escaped names' do
      ast = parser.parse(%q(*::highlight(*), :active-view-transition-type( * ), ::view-transition-old(\2a )))
      expect(ast.find_all(:universal_selector).size).to eq(1)
      expect(ast.find_all(:wildcard_argument).map { |node| node.parent.value })
        .to eq(%w[highlight active-view-transition-type])
      expect(ast.find_all(:argument).map(&:value)).to eq(['*'])
    end

    it 'rejects invalid custom names, separated class components and mixed wildcard lists' do
      invalid = ['::highlight()', '::highlight (x)', '::highlight(.x)', '::highlight(a,b)', '::highlight("x")',
                 '::highlight(InHERIT)', '::highlight(revert-rule)', '::view-transition-old(.D\45 FAULT)',
                 '::view-transition-new(a .x)', '::view-transition-new(*. x)', '::view-transition-old(.a .b)',
                 '::view-transition-group-children(.x)', '::view-transition-group(#id)', '::view-transition-old(x|y)',
                 ':active-view-transition-type(*, x)', ':active-view-transition-type(x, *)',
                 ':active-view-transition-type(x y)', ':active-view-transition-type(-Ua-next)',
                 ':active-view-transition-type(x, n\6f ne)']
      invalid.each do |selector|
        expect { parser.parse(selector) }.to raise_error(Parselly::SyntaxError), selector
      end
    end

    it 'recovers around invalid names without applying their grammar to other pseudo prefixes' do
      source = 'a, ::highlight(default), :highlight(.item), :active-view-transition-type(next, none), ::highlight(none)'
      result = parser.parse(source, tolerant: true)
      expect(result.errors.map { |error| error[:offset] }).to eq([source.index('default'), source.index('none')])
      expect(result.ast.type_names).to eq(['a'])
      expect(result.ast.classes).to eq(['item'])
      expect(result.ast.find_all(:argument).map(&:value)).to eq(['none'])
    end

    it 'keeps signed heading levels in source order with their original byte ranges' do
      source = "木:H\\45 ADING( 0,\r\n+002, -1, 99999 ), :heading, ::heading(.link)"
      ast = parser.parse(source)
      levels = ast.find_all(:pseudo_function).first.children
      expect(levels.map(&:type).uniq).to eq([:integer_argument])
      expect(levels.map(&:value)).to eq(%w[0 +002 -1 99999])
      expect(levels.map(&:raw_value)).to eq(levels.map(&:value))
      expect(levels.map { |level| source.byteslice(level.source_range) }).to eq(levels.map(&:value))
      expect(levels[1].position).to include(line: 2, column: 1)
      expect(ast.pseudo_class_names).to include('heading')
      expect(ast.classes).to eq(['link'])
    end

    it 'rejects non-integers and incomplete heading lists' do
      invalid = ['', ',1', '1,', '1,,2', '1 2', '1.0', '-0.5', '1e2', '+ 1', '2, - 3', '++1',
                 'n', 'odd', '2n+1', '2 of .foo', '"3"', 'calc(1)', 'var(--level)']
      invalid.each do |levels|
        expect { parser.parse(":heading(#{levels})") }.to raise_error(Parselly::SyntaxError), levels
      end
      expect { parser.parse(':heading (1)') }.to raise_error(Parselly::SyntaxError)
    end

    it 'recovers around invalid heading levels without splitting on their commas' do
      source = 'a, :heading(1, 2.5), :is(:heading(-3, +1)), :heading(odd), b'
      result = parser.parse(source, tolerant: true)
      expect(result.errors.map { |error| error[:offset] }).to eq([source.index('2.5'), source.index('odd')])
      expect(result.ast.type_names).to eq(%w[a b])
      expect(result.ast.find_all(:integer_argument).map(&:value)).to eq(%w[-3 +1])
    end

    it 'supports nth-child selector arguments' do
      ast = parser.parse(':nth-child(2n+1 of li.important)')
      pseudo = find_all(ast, :pseudo_function).first
      argument = pseudo.children.first

      expect(argument.type).to eq(:nth_selector_argument)
      expect(argument.children.first.value).to eq('2n+1')
      expect(ast.to_selector).to eq(':nth-child(2n+1 of li.important)')

      keyword = parser.parse(':nth-child(even of .item)')
      keyword_argument = find_all(keyword, :pseudo_function).first.children.first
      expect(keyword_argument.children.first.value).to eq('even')
    end

    it 'allows a selector immediately after a distinct of token' do
      ['.card', '#main', '[hidden]', ':not(.skip)', '*', '|a'].each do |filter|
        source = ":nth-last-child(2n+1 OF#{filter})"
        ast = parser.parse(source)
        expected = parser.parse(":nth-last-child(2n+1 of #{filter})")
        expect(ast.to_selector).to eq(expected.to_selector)
        expect(ast.specificity).to eq(expected.specificity)
        selectors = ast.find_all(:nth_selector_argument).first.children.last
        expect(source.byteslice(selectors.source_range)).to eq(filter)
      end

      expect(parser.parse(':nth-child(3 of.card)').classes).to eq(['card'])
      expect { parser.parse(':nth-child(3of.card)') }.to raise_error(Parselly::SyntaxError)
      expect { parser.parse(':nth-child(3 offset)') }.to raise_error(Parselly::SyntaxError)
    end

    it 'normalizes signed indices and whitespace around the offset' do
      ['+n', '-2', '+3', '+2n + 1', 'n- 2', '2n- 1', '-n- 2', '+N- 3', '-2N - 4'].each do |formula|
        normalized = formula.delete(' ')
        ast = parser.parse(":nth-of-type(#{formula})")
        expect(ast.find_all(:an_plus_b).first.value).to eq(normalized)
        expect(ast.to_selector).to eq(":nth-of-type(#{normalized})")

        filtered = parser.parse(":nth-last-child(#{formula} of .item)")
        expect(filtered.to_selector).to eq(":nth-last-child(#{normalized} of .item)")
        expect(filtered.specificity).to eq([0, 2, 0])
      end
    end

    it 'preserves escapes before An+B offsets' do
      [
        ['n\2d/**/1', 'n\2d 1', 'n-1'],
        ['2n\2d/**/1', '2n\2d 1', '2n-1'],
        ['+n\2D/**/1', '+n\2D 1', '+n-1'],
        ['-n\2d/**/1', '-n\2d 1', '-n-1'],
        ['n\2d /**/1', 'n\2d 1', 'n-1'],
        ['n\00002d/**/1', 'n\00002d1', 'n-1'],
        ['n\-/**/1', 'n\-1', 'n-1'],
        ['n- 2', 'n-2', 'n-2'],
        ['2\6e/**/+1', '2\6e+1', '2n+1']
      ].each do |formula, preserved, normalized|
        source = ":nth-child(#{formula})"
        ast = parser.parse(source)
        index = ast.find_all(:an_plus_b).first
        serialized = ast.to_selector(mode: :preserve)

        expect(index.value).to eq(normalized)
        expect(source.byteslice(index.source_range)).to eq(formula)
        expect(ast.to_selector).to eq(":nth-child(#{normalized})")
        expect(serialized).to eq(":nth-child(#{preserved})")
        expect(parser.parse(serialized).to_selector).to eq(ast.to_selector)
      end
    end

    it 'rejects separated signs, split numbers, decimals and doubled signs' do
      ['- n', '- 2n', '+ n', '+ 2', '2 n', 'n-1 2', '+1.5', '--n', '++2', '+-n', 'n + -2', 'n - +3'].each do |formula|
        expect { parser.parse(":nth-child(#{formula})") }.to raise_error(Parselly::SyntaxError), formula
      end
    end

    it 'distinguishes An+B signs from sibling combinators and hyphenated identifiers' do
      selector = ':has(+ n, a + b, .-item + :nth-child(+n))'
      expect(parser.parse(selector).to_selector).to eq(selector)
      expect(parser.parse(':future(-2n+1)').to_selector).to eq(':future(-2n+1)')
    end

    it 'supports functional pseudo-elements and column combinators' do
      pseudo_element = parser.parse('::slotted(.item)')
      columns = parser.parse('col || td')

      expect(find_all(pseudo_element, :pseudo_element_function).first.value).to eq('slotted')
      expect(find_all(columns, :column_combinator).first.value).to eq('||')
      expect(columns.to_selector).to eq('col || td')
    end

    it 'classifies legacy single-colon pseudo-elements' do
      ast = parser.parse(':before')

      expect(find_all(ast, :pseudo_element).first.value).to eq('before')
      expect(ast.pseudo_element_names).to eq(['before'])
      expect(ast.to_selector).to eq('::before')
      expect(ast.to_selector(mode: :preserve)).to eq(':before')
    end

    it 'allows leading combinators only in relative selector-list pseudo-classes' do
      has = parser.parse(':has(> .item, + .next)')

      expect(has.to_selector).to eq(':has(> .item, + .next)')
      expect { parser.parse(':is(> .item)') }.to raise_error(Parselly::SyntaxError)
      expect { parser.parse(':where(> .item)') }.to raise_error(Parselly::SyntaxError)
      expect { parser.parse(':not(> .item)') }.to raise_error(Parselly::SyntaxError)
    end

    it 'requires parentheses only for known function-only pseudo names' do
      names = %w[:is :where :not :HAS :host-context :nth-of-type :nth-last-child :nth-col
                 :lang :dir :state :active-view-transition-type ::slotted ::part ::highlight ::view-transition-new]
      names.each do |name|
        expect { parser.parse("a#{name}") }.to raise_error(Parselly::SyntaxError, /expected '\('/), name
      end

      valid = ':host, :heading, :future, ::before, ::view-transition, ::state, :highlight'
      expect(parser.parse(valid).to_selector).to eq(valid)
      expect(parser.parse('.item:has', tolerant: true).ast.to_selector).to eq('.item')
    end

    it 'points at the decoded function name and keeps other list entries' do
      source = "木:h\\61 s b, :heading(1), ::SLOTTED, .ok"
      result = parser.parse(source, tolerant: true)
      expect(result.ast.to_selector).to eq(':heading(1), .ok')
      expect(result.errors.map { |e| source.byteslice(e[:offset]...e[:end_offset]) }).to eq(['h\61 s', 'SLOTTED'])
    end

    it 'points to the disallowed selector inside a list function' do
      source = 'a:is(.ok, > b), 例:has(:not(:HAS(.x))), .ok, :has(> b::before)'
      result = parser.parse(source, tolerant: true)
      expect(result.ast.to_selector).to eq('.ok')
      expect(result.errors.map { |e| e[:offset] })
        .to eq(['>', ':HAS', '::before'].map { |token| source.b.index(token) })
      [':has(:has(a))', ':has(:after)', ':has(::part(icon))'].each do |selector|
        expect { parser.parse(selector) }.to raise_error(Parselly::SyntaxError), selector
      end
      valid = 'a:has(> :is(.x, #y)):has(+ b)::after'
      expect(parser.parse(valid).to_selector).to eq(valid)
    end

    it 'requires one compound selector in shadow host and slotted functions' do
      [':host', ':HOST-context', '::slotted'].each do |name|
        ['3', '"x"', '> a', 'a b', '.x, .y', '::before', 'span:after'].each do |argument|
          selector = "#{name}(#{argument})"
          expect { parser.parse(selector) }.to raise_error(Parselly::SyntaxError, /invalid argument/), selector
        end
        selector = "#{name}(a:is(.a, #b))"
        expect(parser.parse(selector).to_selector).to eq(selector)
      end
      expect(parser.parse(':host, ::host(> a), :slotted(+ b)').type_names).to eq(%w[a b])
      result = parser.parse(':host(.x, .y), ::slotted(a::before)', tolerant: true)
      expect(result.errors.map { |e| e[:offset] }).to eq([10, 26])
    end

    it 'handles known pseudo names case-insensitively' do
      expect { parser.parse(':IS(> .item)') }.to raise_error(Parselly::SyntaxError)
      expect(parser.parse(':WHERE(.item)').specificity).to eq([0, 0, 0])

      nth = parser.parse(':Nth-Child(ODD of .item)')
      legacy = parser.parse(':Before')

      expect(find_all(nth, :pseudo_function).first.children.first.type).to eq(:nth_selector_argument)
      expect(find_all(legacy, :pseudo_element).first.value).to eq('Before')
    end

    it 'keeps unknown pseudo-function arguments forward-compatible' do
      ast = parser.parse(':future(> .item)')

      expect(ast.to_selector).to eq(':future(> .item)')
    end

    it 'rejects invalid known pseudo-function arguments' do
      expect { parser.parse(':nth-child(foo)') }.to raise_error(Parselly::SyntaxError)
    end

    it 'recognizes the first of keyword only in a child index expression' do
      ast = parser.parse(':Nth-Child(2n+1 OF of span), :is(div of article)')

      expect(ast.to_selector).to eq(':Nth-Child(2n+1 of of span), :is(div of article)')
      expect(ast.specificities).to eq([[0, 1, 2], [0, 0, 3]])
    end

    it 'rejects malformed indices and relative selectors in an of clause' do
      ['2foo', '2.5', 'n+1.5', 'foo+2 of .x', 'odd of .a, > b'].each do |arg|
        expect { parser.parse(":nth-child(#{arg})") }.to raise_error(Parselly::SyntaxError)
      end
      expect { parser.parse(':nth-of-type(odd of .x)') }.to raise_error(Parselly::SyntaxError)
    end
  end

  describe 'tolerant recovery' do
    it 'reports each invalid list entry at its original offset' do
      result = parser.parse('a, div >, [x=], :lang(en, "fr"), .ok', tolerant: true)

      expect(result.ast.to_selector).to eq('a, :lang(en, "fr"), .ok')
      expect(result.errors.map { |error| error[:offset] }).to eq([8, 13])
    end

    it 'preserves the selectors around lexical errors without splitting nested lists' do
      source = "あ, ???, :is(.bad@, .ignored), #ok, :lang('x,y')"
      result = parser.parse(source, tolerant: true, freeze: true)

      expect(result.ast.to_selector).to eq("あ, #ok, :lang('x,y')")
      expect(result.ast).to be_frozen
      expect(result.errors.map { |e| e[:offset] }).to eq([source.b.index('?'), source.b.index('@')])
      expect(result.first_error[:message]).to include('Unexpected character: ?')
      expect { parser.parse(source) }.to raise_error(Parselly::LexError)
    end

    it 'keeps a complete prefix without turning a broken function into a pseudo-class' do
      expect(parser.parse('a:is(> .bad)', tolerant: true).ast.to_selector).to eq('a')
      expect(parser.parse('a:is (.bad)', tolerant: true).ast.to_selector).to eq('a')
      expect(parser.parse('a:hover .foo >', tolerant: true).ast.to_selector).to eq('a:hover .foo')
      expect(parser.parse('.a:not(.b, .c', tolerant: true).ast.to_selector).to eq('.a')
      expect(parser.parse('a:hover > b[data-x=', tolerant: true).ast.to_selector).to eq('a:hover > b')
      expect(parser.parse(':not(.b, .c', tolerant: true).ast).to be_nil
      expect(parser.parse('.card(', tolerant: true).ast.to_selector).to eq('.card')
      expect(parser.parse('a:is(.b)(', tolerant: true).ast.to_selector).to eq('a:is(.b)')
    end

    it 'keeps preceding selectors when the last entry has an unterminated comment' do
      result = parser.parse("a, b,\r\n/* c, d", tolerant: true)
      expect(result.ast.to_selector).to eq('a, b')
      expect(result.first_error).to include(line: 2, column: 1, offset: 7)
    end

    it 'reports empty entries even if the entire list fails' do
      result = parser.parse(',>,,', tolerant: true)
      expect(result.ast).to be_nil
      expect(result.errors.map { |error| error[:offset] }).to eq([0, 1, 3, 4])
    end

    it 'keeps nested lists intact when recovering top-level selectors' do
      result = parser.parse(':is(.b, #c), div >, :has(> a, .x), span', tolerant: true)

      expect(result).to be_failure
      expect(result.ast.to_selector).to eq(':is(.b, #c), :has(> a, .x), span')
      expect(result.ast.specificities).to eq([[1, 0, 0], [0, 1, 0], [0, 0, 1]])
      expect(result.ast.children.map(&:type)).to eq([:simple_selector_sequence] * 3)
    end

    it 'only reuses complete entries before a mismatched closing delimiter' do
      source = ':is(a, b), c), #d, e], .f'
      result = parser.parse(source, tolerant: true)
      expect(result.ast.to_selector).to eq(':is(a, b), #d, .f')
      expect(result.errors.map { |error| error[:offset] }).to eq([source.index('c)') + 1, source.index(']')])
      expect(result.ast.children).to all(have_attributes(parent: result.ast))
      expect(parser.parse('a, b)', tolerant: true).ast.to_selector).to eq('a')
    end

    it 'checks the depth of completed entries if a later selector fails to parse' do
      result = parser.parse('a > b, .ok, #, :is(c), d', tolerant: true, max_depth: 3)
      expect(result.ast.to_selector).to eq('.ok, d')
      expect(result.errors.map { |error| error[:message] }).to match([/max_depth/, /identifier/, /max_depth/])
    end

    it 'reports invalid An+B expressions even when a partial selector parses' do
      result = parser.parse(':nth-child(foo of .x)', tolerant: true)

      expect(result).to be_failure
      expect(result.first_error).to include(offset: 11)
    end

    it 'validates recovered entries against the original list' do
      result = parser.parse('div >, :nth-child(foo), :is(.a, .b), span', tolerant: true)

      expect(result.ast.to_selector).to eq(':is(.a, .b), span')
    end

    it 'keeps quoted commas and resumes after a broken attribute' do
      result = parser.parse('[title="x,y"], [oops, span', tolerant: true)

      expect(result.ast.to_selector).to eq('[title="x,y"], span')
    end

    it 'recovers valid selector-list entries after an invalid entry' do
      result = parser.parse('div, [=bad], span', tolerant: true)

      expect(result).to be_failure
      expect(result.ast.to_selector).to eq('div, span')
      expect(result.first_error).to include(:message, :line, :column, :offset)
    end

    it 'recovers from empty selector-list entries by keeping valid entries' do
      result = parser.parse('div,, span,', tolerant: true)

      expect(result.ast.to_selector).to eq('div, span')
      expect(result.errors).not_to be_empty
    end

    it 'recovers selector-list entries that fail known pseudo validation' do
      result = parser.parse(':is(> .item), :nth-child(foo), span', tolerant: true)

      expect(result.ast.to_selector).to eq('span')
      expect(result.errors).not_to be_empty
    end
  end

  describe 'resource limits' do
    it 'keeps tokens captured by a parser subclass independent' do
      tracing_parser = Class.new(described_class) do
        attr_reader :tokens_read

        def next_token
          super.tap { |token| (@tokens_read ||= []) << token }
        end
      end.new
      tracing_parser.parse('a.card')
      expect(tracing_parser.tokens_read.map(&:first)).to eq([:IDENT, :DOT, :IDENT, false])
    end

    it 'releases selector data between parses, including after syntax errors' do
      parser.parse('.previous-success')
      expect(Marshal.dump(parser)).not_to include('previous-success')
      expect { parser.parse('.previous-error >') }.to raise_error(Parselly::SyntaxError)
      expect(Marshal.dump(parser)).not_to include('previous-error')
      expect(parser.parse('.next').classes).to eq(['next'])
    end

    it 'supports max length and max token limits' do
      expect { parser.parse('div', max_length: 2) }.to raise_error(Parselly::ParseError)
      expect { parser.parse('div.class', max_tokens: 2) }.to raise_error(Parselly::ParseError)
    end

    it 'supports max depth limits' do
      expect { parser.parse('div > span', max_depth: 2) }.to raise_error(Parselly::ParseError)
    end

    it 'counts the enclosing list and nth filter levels during recovery' do
      source = 'main, a:nth-child(2n of .active), footer'
      expect(parser.parse(source, max_depth: 7).to_selector).to eq(source)
      result = parser.parse(source, max_depth: 6, tolerant: true)
      expect(result.ast.to_selector).to eq('main, footer')
      expect(result.first_error[:offset]).to eq(source.index('.active'))
    end

    it 'never returns a tree over max_depth during recovery' do
      result = parser.parse('div > span', max_depth: 3, tolerant: true)
      expect(result.ast).to be_nil
      expect(result.first_error[:message]).to include('max_depth 3')
      list = parser.parse('a, div > span, b', max_depth: 3, tolerant: true)
      expect(list.ast.to_selector).to eq('a, b')
    end

    it 'validates deeply nested functions without overflowing the stack' do
      source = ':is(' * 2_000 + '.item' + ')' * 2_000
      expect { parser.parse(source, max_depth: 20) }.to raise_error(Parselly::ParseError, /max_depth/)
      expect(parser.parse(source, freeze: true).classes).to eq(['item'])
    end
  end

  describe 'parse options' do
    it 'can freeze parsed trees' do
      ast = parser.parse('div.foo', freeze: true)

      expect(ast).to be_frozen
      expect(ast.children).to be_frozen
    end
  end

  describe 'invalid selector fixtures' do
    it 'explains missing names, operands and closing delimiters at the original end position' do
      {
        '' => 'expected a selector',
        'a,' => "expected a selector after ','",
        'a >' => "expected a selector after '>'",
        'a#' => "expected an identifier after '#'",
        'a.' => "expected an identifier after '.'",
        'a[' => 'expected an attribute name',
        '[svg|' => "expected a name after '|'",
        '[x^=' => "expected an attribute value after '^='",
        ':has(' => 'expected a function argument',
        ':lang(en,' => "expected another argument after ','",
        ':nth-child(2n of ' => "expected a selector after 'of'",
        ':nth-child(2n -' => "expected a number after '-'",
        ':nth-child(+' => "expected a number or formula after '+'",
        ':not(:is(a, b)' => "expected ')'",
        ":has(> あ\r\n[lang" => "expected ']'"
      }.each do |source, reason|
        expect { parser.parse(source) }.to raise_error(Parselly::SyntaxError) do |error|
          expect(error.message).to include(reason)
          expect(error.source_range).to eq(source.bytesize...source.bytesize)
        end
      end
    end

    it 'identifies each incomplete selector in a recovered list' do
      result = parser.parse('a, b >, c., . bad, d', tolerant: true)
      expect(result.ast.to_selector).to eq('a, d')
      expect(result.errors.map { |error| error[:message] }).to match([
        /expected a selector after '>'/, /expected an identifier after '\.'/,
        /unexpected whitespace before this token/
      ])
    end

    it 'rejects malformed selectors in strict mode' do
      selectors = [
        'div..foo',
        '#',
        '.',
        '[attr=]',
        '[=value]',
        ':not()',
        ':nth-child(foo)',
        'div >',
        ',div',
        'div,',
        'div,,span',
        'div*'
      ]

      selectors.each do |selector|
        expect { parser.parse(selector) }.to raise_error(Parselly::ParseError), selector
      end
    end
  end

  describe 'round trips' do
    it 'serializes long combinator chains and nested functions without recursion' do
      chain = 'a > ' * 3_000 + 'b.x'
      nested = ':is(.other, ' * 1_000 + ':has(> a, + b)' + ')' * 1_000
      expect(parser.parse(chain).to_selector).to eq(chain)
      expect(parser.parse(nested).to_selector(mode: :preserve)).to eq(nested)
    end

    it 'keeps normalized serialization stable' do
      selectors = [
        'div.foo',
        '.foo\\:bar:hover',
        '[data-x="a\\"b"]',
        ':is(.a, #b)',
        ':nth-child(2n+1 of li.item)',
        'svg|a[*|href]'
      ]

      selectors.each do |selector|
        serialized = parser.parse(selector).to_selector
        expect(parser.parse(serialized).to_selector).to eq(serialized)
      end
    end

    it 'preserves raw selector spelling where raw values are retained' do
      selectors = [
        '.\\31 23',
        '#\\31 id',
        "[data-x='a\\'b']",
        '[type="button" i]',
        'svg|a[*|href]'
      ]

      selectors.each do |selector|
        expect(parser.parse(selector).to_selector(mode: :preserve)).to eq(selector)
      end
    end
  end

  describe 'property-style smoke tests' do
    it 'parses and serializes generated simple selector combinations' do
      bases = %w[div span article]
      classes = %w[.a .b .c]
      pseudos = %w[:hover :focus]

      bases.product(classes, pseudos).each do |base, klass, pseudo|
        selector = "#{base}#{klass}#{pseudo}"
        ast = parser.parse(selector)

        expect(ast.to_selector).to eq(selector)
        expect(parser.parse(ast.to_selector).to_selector).to eq(selector)
      end
    end

    it 'keeps tolerant mode from leaking exceptions for malformed fixtures' do
      selectors = ['div >', 'div,,span', '[=bad]', ':nth-child(foo)', 'div@class']

      selectors.each do |selector|
        expect { parser.parse(selector, tolerant: true) }.not_to raise_error
      end
    end
  end

  describe 'selector compatibility fixtures' do
    it 'accepts representative selectors used by browser selector engines' do
      selectors = [
        'section article.card[data-state="ready"]:not(.disabled)',
        ':is(h1, h2, h3)',
        ':where(.dialog, [role="dialog"])',
        'article:has(> h2, img.featured)',
        ':nth-child(-n+3 of li.important)',
        '[type="button" i]',
        'svg|a[*|href]',
        'col || td'
      ]

      selectors.each do |selector|
        expect { parser.parse(selector) }.not_to raise_error, selector
      end
    end

    it 'rejects selectors outside the accepted selector grammar' do
      selectors = [
        '> .item',
        ':is(> .item)',
        ':where(+ .item)',
        ':not(~ .item)',
        ':nth-child(2 of)',
        '[attr==value]',
        'div,'
      ]

      selectors.each do |selector|
        expect { parser.parse(selector) }.to raise_error(Parselly::ParseError), selector
      end
    end
  end
end
