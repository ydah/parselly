# frozen_string_literal: true

RSpec.describe Parselly::Node do
  let(:parser) { Parselly::Parser.new }

  describe '#initialize' do
    it 'exposes an exclusive byte range only when both offsets are available' do
      expect(described_class.new(:class_selector, 'x').source_range).to be_nil
      expect(described_class.new(:class_selector, 'x', offset: 3).source_range).to be_nil
      expect(described_class.new(:class_selector, 'x', start_offset: 3, end_offset: 5).source_range).to eq(3...5)
    end

    it 'accepts position via keyword arguments' do
      node = Parselly::Node.new(:type_selector, 'div', line: 1, column: 2, offset: 3)
      expect(node.position).to eq({ line: 1, column: 2, offset: 3 })
    end

    it 'keeps parsed positions independent even when several nodes share a start token' do
      ast = parser.parse("あ\r\n .card")
      sequence = ast.find_all(:simple_selector_sequence).last
      klass = sequence.children.first
      position = klass.position
      expect(position).to eq(
        line: 2, column: 2, offset: 6, start_line: 2, start_column: 2, start_offset: 6,
        end_line: 2, end_column: 3, end_offset: 7
      )
      expect(klass.position).to be(position)
      position[:line] = 99
      expect(sequence.position[:line]).to eq(2)
      expect(klass.source_range).to eq(6...11)
      expect(klass.to_h[:position][:line]).to eq(99)
    end

    it 'merges keyword position with provided position hash' do
      node = Parselly::Node.new(:type_selector, 'div', { line: 5, column: 6 }, offset: 7)
      expect(node.position).to eq({ line: 5, column: 6, offset: 7 })
    end

    it 'copies an opening position from a node without sharing editable hashes' do
      first = parser.parse('a.b').children.first
      parent = described_class.new(:selector, nil, first, 8)
      expect(parent.source_range).to eq(0...8)
      expect(parent.position).to eq(first.position)
      parent.position[:line] = 5
      expect(first.position[:line]).to eq(1)

      other = described_class.new(:selector, nil, parent, 12)
      other.position[:line] = 9
      expect(parent.position[:line]).to eq(5)
    end

    it 'merges position overrides without changing the token' do
      token = Parselly::Lexer.new('div', compact_positions: true).tokenize.first
      node = described_class.new(:type_selector, 'div', token.position, line: 99, start_offset: 4, end_offset: 7)
      expect(node.position).to include(line: 99, column: 1, start_offset: 4, end_offset: 7)
      expect(node.source_range).to eq(4...7)
      expect(token.position[:line]).to eq(1)
    end

    it 'takes a snapshot of a mutable token position' do
      position = Parselly::Lexer.new('abc', compact_positions: true).tokenize.first.position.dup
      node = described_class.new(:type_selector, 'abc', position)
      copy = node.deep_dup
      position.line = 12
      expect([node, copy].map { |item| item.position[:line] }).to eq([1, 1])
    end

    it 'initializes position fields before a subclass exposes a read-only view' do
      subclass = Class.new(described_class) do
        def position
          super.dup.freeze
        end
      end
      node = subclass.new(:type_selector, 'x', line: 2, start_offset: 4, end_offset: 5)
      expect(node.position).to eq(line: 2, start_offset: 4, end_offset: 5)
      expect(node.source_range).to eq(4...5)
    end

    it 'accepts range positions when a position hash is converted to keywords' do
      node = Parselly::Node.new(
        :type_selector,
        'div',
        **{
          line: 1,
          column: 2,
          offset: 3,
          start_line: 1,
          start_column: 2,
          start_offset: 3,
          end_line: 1,
          end_column: 5,
          end_offset: 6
        }
      )

      expect(node.position).to include(
        line: 1,
        column: 2,
        offset: 3,
        start_line: 1,
        start_column: 2,
        start_offset: 3,
        end_line: 1,
        end_column: 5,
        end_offset: 6
      )
    end
  end

  describe '#id?' do
    it 'returns true when node contains an ID selector' do
      ast = parser.parse('#myid')
      expect(ast.id?).to be true
    end

    it 'returns false when node does not contain an ID selector' do
      ast = parser.parse('.myclass')
      expect(ast.id?).to be false
    end

    it 'returns true when descendant contains an ID selector' do
      ast = parser.parse('div#myid')
      expect(ast.id?).to be true
    end
  end

  describe '#id' do
    it 'extracts the ID value from an ID selector' do
      ast = parser.parse('#myid')
      expect(ast.id).to eq('myid')
    end

    it 'returns nil when no ID selector is present' do
      ast = parser.parse('.myclass')
      expect(ast.id).to be_nil
    end

    it 'extracts the ID value from a compound selector' do
      ast = parser.parse('div#myid.myclass')
      expect(ast.id).to eq('myid')
    end
  end

  describe '#classes' do
    it 'extracts a single class name' do
      ast = parser.parse('.myclass')
      expect(ast.classes).to eq(['myclass'])
    end

    it 'extracts multiple class names' do
      ast = parser.parse('.foo.bar.baz')
      expect(ast.classes).to eq(['foo', 'bar', 'baz'])
    end

    it 'returns empty array when no class selectors are present' do
      ast = parser.parse('#myid')
      expect(ast.classes).to eq([])
    end

    it 'extracts class names from a compound selector' do
      ast = parser.parse('div.foo#myid.bar')
      expect(ast.classes).to eq(['foo', 'bar'])
    end
  end

  describe '#attribute?' do
    it 'returns true when node contains an attribute selector' do
      ast = parser.parse('[disabled]')
      expect(ast.attribute?).to be true
    end

    it 'returns false when node does not contain an attribute selector' do
      ast = parser.parse('.myclass')
      expect(ast.attribute?).to be false
    end

    it 'returns true when descendant contains an attribute selector' do
      ast = parser.parse('input[type="text"]')
      expect(ast.attribute?).to be true
    end
  end

  describe '#attributes' do
    it 'extracts a simple attribute selector' do
      ast = parser.parse('[disabled]')
      expect(ast.attributes).to eq([{ name: 'disabled' }])
    end

    it 'extracts attribute with equality operator' do
      ast = parser.parse('[type="text"]')
      expect(ast.attributes).to eq([{ name: 'type', operator: '=', value: 'text' }])
    end

    it 'extracts attribute with includes operator' do
      ast = parser.parse('[class~="highlight"]')
      expect(ast.attributes).to eq([{ name: 'class', operator: '~=', value: 'highlight' }])
    end

    it 'extracts attribute with prefix match operator' do
      ast = parser.parse('[href^="https"]')
      expect(ast.attributes).to eq([{ name: 'href', operator: '^=', value: 'https' }])
    end

    it 'extracts attribute with suffix match operator' do
      ast = parser.parse('[src$=".png"]')
      expect(ast.attributes).to eq([{ name: 'src', operator: '$=', value: '.png' }])
    end

    it 'extracts attribute with substring match operator' do
      ast = parser.parse('[title*="test"]')
      expect(ast.attributes).to eq([{ name: 'title', operator: '*=', value: 'test' }])
    end

    it 'extracts attribute with dash match operator' do
      ast = parser.parse('[lang|="en"]')
      expect(ast.attributes).to eq([{ name: 'lang', operator: '|=', value: 'en' }])
    end

    it 'extracts multiple attributes' do
      ast = parser.parse('[type="text"][disabled]')
      expect(ast.attributes).to contain_exactly(
        { name: 'type', operator: '=', value: 'text' },
        { name: 'disabled' }
      )
    end

    it 'returns empty array when no attribute selectors are present' do
      ast = parser.parse('.myclass')
      expect(ast.attributes).to eq([])
    end
  end

  describe '#attribute_selectors' do
    it 'extracts a simple attribute selector' do
      ast = parser.parse('[disabled]')
      selector = ast.attribute_selectors.first
      expect(selector).to include(name: 'disabled', raw_name: 'disabled')
      expect(selector[:position]).to include(line: 1, column: 1, offset: 0)
    end

    it 'extracts attribute selector with operator and value' do
      ast = parser.parse('[type="text"]')
      selector = ast.attribute_selectors.first
      expect(selector).to include(
        name: 'type',
        raw_name: 'type',
        operator: '=',
        value: 'text',
        raw_value: 'text',
        quote: '"'
      )
      expect(selector[:position]).to include(line: 1, column: 2, offset: 1)
    end
  end

  describe '#pseudo_classes' do
    it 'extracts a pseudo-class' do
      ast = parser.parse(':hover')
      expect(ast.pseudo_classes).to eq(['hover'])
    end

    it 'extracts a pseudo-element' do
      ast = parser.parse('::before')
      expect(ast.pseudo_classes).to eq(['before'])
    end

    it 'extracts a pseudo-function' do
      ast = parser.parse(':nth-child(2)')
      expect(ast.pseudo_classes).to eq(['nth-child'])
    end

    it 'extracts multiple pseudo-classes' do
      ast = parser.parse('a:hover:focus')
      expect(ast.pseudo_classes).to eq(['hover', 'focus'])
    end

    it 'extracts mixed pseudo-classes and pseudo-elements' do
      ast = parser.parse('p:first-child::before')
      expect(ast.pseudo_classes).to eq(['first-child', 'before'])
    end

    it 'returns empty array when no pseudo-classes are present' do
      ast = parser.parse('.myclass')
      expect(ast.pseudo_classes).to eq([])
    end
  end

  describe 'selector extraction APIs' do
    it 'extracts ids, pseudo names, type names, and combinators separately' do
      ast = parser.parse('article#one#two.card:has(img)::before > svg|a')

      expect(ast.ids).to eq(['one', 'two'])
      expect(ast.pseudo_class_names).to eq([])
      expect(ast.pseudo_function_names).to eq(['has'])
      expect(ast.pseudo_element_names).to eq(['before'])
      expect(ast.type_names).to eq(['article', 'img', 'a'])
      expect(ast.combinators.map { |combinator| combinator[:type] }).to include(:child_combinator)
    end

    it 'calculates selector specificity' do
      expect(parser.parse('#id.foo[attr]:hover').specificity).to eq([1, 3, 0])
      expect(parser.parse(':where(#id.foo)').specificity).to eq([0, 0, 0])
      expect(parser.parse(':is(.foo, #bar)').specificity).to eq([1, 0, 0])
    end

    it 'includes selector arguments of shadow host and slotted selectors' do
      ast = parser.parse(':host(#app), :host-context(.dark), slot::slotted(a.link), ::part(icon)')
      expect(ast.specificities).to eq([[1, 1, 0], [0, 2, 0], [0, 1, 3], [0, 0, 1]])
      expect(parser.parse(':where(:host(#id))::SLOTTED(:is(.a, #b))').specificity).to eq([1, 0, 1])
    end

    it 'scores a lone wildcard separately from named highlights and view transitions' do
      ast = parser.parse('p::HIGHLIGHT(*), p::highlight(\*), ::view-transition-old(*), ::view-transition-new(*.fade)')
      expect(ast.specificities).to eq([[0, 0, 1], [0, 0, 2], [0, 0, 0], [0, 0, 1]])
      expect(parser.parse(':active-view-transition-type(*)').specificity).to eq([0, 1, 0])
      expect(parser.parse('::slotted(*)').specificity).to eq([0, 0, 1])
    end

    it 'renders heading levels as integers and counts the pseudo-class once' do
      source = 'h2:HEADING( +01, 2 ,-3 ), :heading, :where(:heading(1, 2))'
      ast = parser.parse(source, freeze: true)
      rendered = 'h2:HEADING(+01, 2, -3), :heading, :where(:heading(1, 2))'
      expect(ast.to_selector).to eq(rendered)
      expect(ast.to_selector(mode: :preserve)).to eq(rendered)
      expect(ast.specificities).to eq([[0, 1, 1], [0, 1, 0], [0, 0, 0]])
      expect(parser.parse(rendered).specificities).to eq(ast.specificities)
      levels = ast.deep_dup.find_all(:integer_argument)
      expect(levels.map(&:to_selector)).to eq(%w[+01 2 -3 1 2])
      levels.first.value.replace('4')
      expect(levels.first.to_selector).to eq('4')
      expect(levels.first.to_selector(mode: :preserve)).to eq('+01')
    end

    it 'calculates specificity on deep selectors and nested pseudo-classes' do
      expect(parser.parse('a > ' * 3_000 + 'b.x').specificity).to eq([0, 1, 3_001])
      nested = ':not(.a, ' * 1_000 + ':nth-child(2n of .a, #id)' + ')' * 1_000
      expect(parser.parse(nested).specificity).to eq([1, 1, 0])
    end

    it 'adds only the maximum from each list to the enclosing selector' do
      ast = parser.parse('li:is(a.x, #id):not(.a.b, span):where(#other), #x.y')
      expect(ast.specificities).to eq([[1, 2, 1], [1, 1, 0]])
      expect(ast.specificity).to eq([1, 2, 1])
    end

    it 'keeps the best score independent while comparing nested lists' do
      source = ':is(#a, .b.c, div):not(:is(.d, span), #e.f), #g, #h.i, button'
      ast = parser.parse(source, freeze: true)
      scores = ast.specificities
      expect(scores).to eq([[2, 1, 0], [1, 0, 0], [1, 1, 0], [0, 0, 1]])
      expect(ast.specificity).to eq(scores.max)
      scores.first.fill(0)
      expect(ast.specificity).to eq([2, 1, 0])
    end

    it 'returns one specificity per selector in source order, including duplicates' do
      ast = parser.parse('a, :is(.card, #main), a, .card')

      expect(ast.specificities).to eq([[0, 0, 1], [1, 0, 0], [0, 0, 1], [0, 1, 0]])
      expect(ast.specificity).to eq([1, 0, 0])
    end

    it 'returns a single specificity for a lone selector or its compound node' do
      ast = parser.parse('a.card')

      expect(ast.specificities).to eq([[0, 1, 1]])
      expect(ast.children.first.specificities).to eq([[0, 1, 1]])
    end

    it 'serializes to hashes and supports pattern matching keys' do
      ast = parser.parse('.foo')

      expect(ast.to_h).to include(type: :selector_list)
      expect(ast.as_json).to eq(ast.to_h)
      expect(ast.deconstruct_keys([:type])).to eq(type: :selector_list)
    end

    it 'keeps child order and omits absent fields when deconstructing a tree' do
      ast = parser.parse('a.foo, b')
      hash = ast.to_h
      expect(hash[:children].first[:children].map { |child| child[:value] }).to eq(%w[a foo])
      expect(hash[:children].last[:children].first[:value]).to eq('b')
      expect(ast.deconstruct_keys([:children, :type, :value])).to eq(hash.slice(:children, :type))
      expect(ast.deconstruct_keys(nil)).to eq(hash)
      expect(described_class.new(:root).to_h).to eq(type: :root, children: [])
    end

    it 'exports deeply nested nodes without consuming the Ruby call stack' do
      tree = described_class.new(:id_selector, 'target')
      8_000.times do
        parent = described_class.new(:selector_list)
        parent.add_child(tree)
        tree = parent
      end

      expect(tree.deconstruct_keys([:type])).to eq(type: :selector_list)
      hash = tree.to_h
      8_000.times { hash = hash.fetch(:children).first }
      expect(hash).to include(type: :id_selector, value: 'target')
    end
  end

  describe 'nested selector specificity' do
    it 'counts each explicit nesting selector and preserves it when serializing' do
      sequence = parser.parse('&&.active', nesting: true)
      expect(sequence.to_selector).to eq('&&.active')
      expect(sequence.to_selector(mode: :preserve)).to eq('&&.active')
      expect(sequence.compound_selector?).to be(true)
      expect(sequence.specificity).to eq([0, 1, 0])
      expect(sequence.specificity(parent_specificity: [1, 2, 3])).to eq([2, 5, 6])
    end

    it 'finds explicit parents inside selector arguments and discounts those in :where()' do
      source = ':where(&), &:is(&, .low), > &, :nth-child(2n of &.x), :has(> .x), :is([x="&"], .\&)'
      ast = parser.parse(source, nesting: true)
      expect(ast.to_selector).to eq(source)
      expect(ast.specificities(parent_specificity: [1, 0, 1])).to eq([
        [0, 0, 0], [2, 0, 2], [2, 0, 2], [1, 2, 1], [1, 1, 1], [1, 1, 1]
      ])
    end

    it 'counts the implied parent once per relative selector, including inside multi-level rules' do
      parent = parser.parse('article, #main.card').specificity.freeze
      rules = parser.parse('> img, .title, :is(a, #link)', relative: true, freeze: true)
      expect(rules.specificities(parent_specificity: parent)).to eq([[1, 1, 1], [1, 2, 0], [2, 1, 0]])
      score = rules.specificity(parent_specificity: parent)
      expect(score).to eq([2, 1, 0])
      expect(parser.parse('.item').specificity(parent_specificity: score)).to eq([2, 2, 0])
      expect(rules.specificity).to eq([1, 0, 0])
    end

    it 'rejects malformed parent scores' do
      ast = parser.parse('li')
      [[], [0, 1], [1, -1, 0], [0, 1.2, 0], false, 'bad'].each do |score|
        expect { ast.specificity(parent_specificity: score) }.to raise_error(ArgumentError, /parent_specificity/)
        expect { ast.specificities(parent_specificity: score) }.to raise_error(ArgumentError, /parent_specificity/)
      end
    end
  end

  describe '#each' do
    it 'prints positions and initial indentation in tree order' do
      ast = parser.parse('a.x')
      expect(ast.to_tree(1)).to eq([
        '  selector_list [1:1]',
        '    simple_selector_sequence [1:1]',
        '      type_selector("a") [1:1]',
        '      class_selector("x") [1:2]'
      ].join("\n"))
    end

    it 'traverses nodes in depth-first order' do
      root = described_class.new(:root)
      child_a = described_class.new(:child_a)
      child_b = described_class.new(:child_b)
      grandchild = described_class.new(:grandchild)

      root.add_child(child_a)
      root.add_child(child_b)
      child_a.add_child(grandchild)

      types = root.each.map(&:type)
      expect(types).to eq([:root, :child_a, :grandchild, :child_b])
    end

    it 'returns an enumerator when no block is given' do
      root = described_class.new(:root)
      expect(root.each).to be_a(Enumerator)
    end
  end

  describe '#find_all' do
    it 'supports the Enumerable block and enumerator forms' do
      ast = parser.parse('#main.card > a.card')
      expect(ast.find_all { |node| node.value == 'card' }).to eq(ast.find_all(:class_selector))
      expect(ast.find_all).to be_a(Enumerator)
      expect(ast.find_all.each { |node| node.value == 'main' }).to eq(ast.find_all(:id_selector))
      expect(ast.find_all(nil)).to eq([])
    end

    it 'keeps duplicate matches in source order for nested and edited selectors' do
      ast = parser.parse('a#main.x:has(> .y#sub), b#main.x')
      expect(ast.id).to eq('main')
      expect(ast.ids).to eq(%w[main sub main])
      expect(ast.classes).to eq(%w[x y x])
      ast.find_all(:class_selector)[1].value = 'changed'
      expect(ast.classes).to eq(%w[x changed x])
    end

    it 'finds all nodes of a given type' do
      root = described_class.new(:root)
      node_a = described_class.new(:target)
      node_b = described_class.new(:target)

      root.add_child(node_a)
      root.add_child(described_class.new(:other))
      node_a.add_child(node_b)

      matches = root.find_all(:target)
      expect(matches).to contain_exactly(node_a, node_b)
    end
  end

  describe '#compound_selector?' do
    it 'returns false for a single type selector' do
      ast = parser.parse('div')
      expect(ast.compound_selector?).to be false
    end

    it 'returns false for a single class selector' do
      ast = parser.parse('.myclass')
      expect(ast.compound_selector?).to be false
    end

    it 'returns false for a single ID selector' do
      ast = parser.parse('#myid')
      expect(ast.compound_selector?).to be false
    end

    it 'returns true for type and class selector' do
      ast = parser.parse('div.myclass')
      expect(ast.compound_selector?).to be true
    end

    it 'returns true for type and ID selector' do
      ast = parser.parse('div#myid')
      expect(ast.compound_selector?).to be true
    end

    it 'returns true for type, ID, and class selector' do
      ast = parser.parse('div#myid.myclass')
      expect(ast.compound_selector?).to be true
    end

    it 'returns true for type and attribute selector' do
      ast = parser.parse('input[type="text"]')
      expect(ast.compound_selector?).to be true
    end

    it 'returns true for type and pseudo-class selector' do
      ast = parser.parse('a:hover')
      expect(ast.compound_selector?).to be true
    end

    it 'returns true for class and pseudo-class selector' do
      ast = parser.parse('.button:hover')
      expect(ast.compound_selector?).to be true
    end

    it 'returns true for multiple classes' do
      ast = parser.parse('.foo.bar')
      expect(ast.compound_selector?).to be true
    end
  end

  describe '#to_selector' do
    it 'omits the of separator after removing an nth-child filter' do
      ast = parser.parse('li:nth-child(2n of .featured)')
      argument = ast.find_all(:nth_selector_argument).first
      filter = argument.remove_child(1)
      expect(ast.to_selector).to eq('li:nth-child(2n)')
      expect(ast.to_selector(mode: :preserve)).to eq('li:nth-child(2n)')
      expect(ast.specificity).to eq([0, 1, 1])
      argument.add_child(filter)
      expect(ast.to_selector).to eq('li:nth-child(2n of .featured)')
    end

    it 'converts a type selector back to string' do
      ast = parser.parse('div')
      expect(ast.to_selector).to eq('div')
    end

    it 'converts a class selector back to string' do
      ast = parser.parse('.myclass')
      expect(ast.to_selector).to eq('.myclass')
    end

    it 'converts an ID selector back to string' do
      ast = parser.parse('#myid')
      expect(ast.to_selector).to eq('#myid')
    end

    it 'converts a universal selector back to string' do
      ast = parser.parse('*')
      expect(ast.to_selector).to eq('*')
    end

    it 'keeps literal asterisks distinct from type and namespace wildcards' do
      source = '\*, svg|\*, \*|a, \*|*, [\*|x], [\2A |x="yes"], *|*, *|a, [*|x]'
      ast = parser.parse(source)
      normalized = ast.to_selector

      expect(normalized).to eq('\*, svg|\*, \*|a, \*|*, [\*|x], [\*|x="yes"], *|*, *|a, [*|x]')
      expect(parser.parse(normalized).specificities).to eq(ast.specificities)
      expect(ast.to_selector(mode: :preserve)).to eq(source)
      expect(ast.find_all(:attribute).first.to_selector).to eq('\*|x')
    end

    it 'retains escapes in An+B terms when serializing or editing an index' do
      source = 'li:nth-child(2\6e + 1 of .row), :nth-last-child(\6f dd), :nth-of-type(-n- 3)'
      ast = parser.parse(source)
      preserved = 'li:nth-child(2\6e +1 of .row), :nth-last-child(\6f dd), :nth-of-type(-n-3)'
      expect(ast.to_selector(mode: :preserve)).to eq(preserved)
      expect(ast.to_selector).to eq('li:nth-child(2n+1 of .row), :nth-last-child(odd), :nth-of-type(-n-3)')
      expect(parser.parse(preserved).specificities).to eq(ast.specificities)

      index = ast.find_all(:an_plus_b).last
      index.value.replace('even')
      expect(index.to_selector).to eq('even')
      expect(index.to_selector(mode: :preserve)).to eq('-n-3')
    end

    {
      '.\61/**/b' => ['.\61  b', '.a b'],
      '.\a/**/.b' => ['.\a  .b', '.\a  .b'],
      'ns|\000061/**/b' => ['ns|\000061  b', 'ns|a b'],
      '::part(\61/**/b)' => ['::part(\61  b)', '::part(a b)'],
      '[x=foo\41/**/i]' => ['[x=foo\41  i]', '[x="fooA" i]'],
      ':nth-child(\6e/**/of .a)' => [':nth-child(\6e  of .a)', ':nth-child(n of .a)'],
      '.\61/**/>b, .\61/**/+b, .\61/**/~b, .\61/**/||b' =>
        ['.\61  > b, .\61  + b, .\61  ~ b, .\61  || b', '.a > b, .a + b, .a ~ b, .a || b']
    }.each do |source, (preserved, normalized)|
      it "keeps whitespace after the raw hex escape in #{source}" do
        ast = parser.parse(source, freeze: true)
        expect(ast.to_selector).to eq(normalized)
        expect(ast.to_selector(mode: :preserve)).to eq(preserved)

        reparsed = parser.parse(preserved)
        expect(reparsed.to_selector).to eq(normalized)
        expect(reparsed.to_selector(mode: :preserve)).to eq(preserved)
      end
    end

    it 'uses existing escape terminators and preserves escapes next to punctuation or at the end' do
      source = ".\\61\t b, .\\61\n b, " \
               '.\61.b, :\61(.b), [\61=\61], [\61] p, [x="\61" i] p, a:is(.\61) .b, .\61'
      expect(parser.parse(source).to_selector(mode: :preserve)).to eq(source)
    end

    it 'distinguishes a raw hex escape from a literal backslash followed by hex digits' do
      escaped_backslash = '\\' * 2
      source = ".#{escaped_backslash}61 b, .#{escaped_backslash}\\61/**/b"
      expected = ".#{escaped_backslash}61 b, .#{escaped_backslash}\\61  b"
      expect(parser.parse(source).to_selector(mode: :preserve)).to eq(expected)
    end

    it 'distinguishes a raw hex escape from a multibyte character containing a backslash byte' do
      source = '.ソa b, .ソ\61/**/b'.encode('Windows-31J')
      expected = '.ソa b, .ソ\61  b'.encode('Windows-31J')
      expect(parser.parse(source).to_selector(mode: :preserve)).to eq(expected)
    end

    it 'preserves escaped highlight names and adjacent view transition classes' do
      source = '::highlight(\2a ), ::view-transition-new(card.\66 ade.in), ::view-transition-old(.out)'
      ast = parser.parse(source, freeze: true)
      expect(ast.to_selector(mode: :preserve)).to eq(source)
      expect(ast.to_selector).to eq('::highlight(\*), ::view-transition-new(card.fade.in), ::view-transition-old(.out)')
      expect(parser.parse(ast.to_selector).specificities).to eq([[0, 0, 1]] * 3)

      copy = ast.deep_dup
      transition = copy.find_all(:pseudo_element_function)[1]
      transition.children[1].value = 'fade.out'
      expect(transition.to_selector).to eq('::view-transition-new(card.fade\.out.in)')
      expect(transition.children[1].to_selector).to eq('.fade\.out')
      expect(ast.to_selector(mode: :preserve)).to eq(source)
    end

    it 'allows an escaped local name in a manually constructed wildcard namespace' do
      node = described_class.new(:type_selector, '1st', raw_value: '\31 st', namespace: '*')
      expect(node.to_selector).to eq('*|\31 st')
    end

    it 'escapes controls and the active delimiter in attributes and quoted arguments' do
      source = %q([title="\1 \9 \a \d \c \1f \7f z"]:lang('q\'\a \7f "'))
      ast = parser.parse(source)

      expect(ast.to_selector).to eq(source)
      expect(ast.to_selector(mode: :preserve)).to eq(source)
      expect(parser.parse(ast.to_selector).attributes).to eq(ast.attributes)
      expect(described_class.new(:argument, "a\0b", quote: '"').to_selector).to eq("\"a\uFFFDb\"")
    end

    it 'converts a compound selector back to string' do
      ast = parser.parse('div.foo#bar')
      expect(ast.to_selector).to eq('div.foo#bar')
    end

    it 'converts a child combinator selector back to string' do
      ast = parser.parse('div > span')
      expect(ast.to_selector).to eq('div > span')
    end

    it 'converts an adjacent combinator selector back to string' do
      ast = parser.parse('h1 + h2')
      expect(ast.to_selector).to eq('h1 + h2')
    end

    it 'converts a sibling combinator selector back to string' do
      ast = parser.parse('h1 ~ h2')
      expect(ast.to_selector).to eq('h1 ~ h2')
    end

    it 'converts a simple attribute selector back to string' do
      ast = parser.parse('[disabled]')
      expect(ast.to_selector).to eq('[disabled]')
    end

    it 'converts an attribute selector with equality operator back to string' do
      ast = parser.parse('[type="text"]')
      expect(ast.to_selector).to eq('[type="text"]')
    end

    it 'converts an attribute selector with includes operator back to string' do
      ast = parser.parse('[class~="highlight"]')
      expect(ast.to_selector).to eq('[class~="highlight"]')
    end

    it 'converts an attribute selector with prefix match operator back to string' do
      ast = parser.parse('[href^="https"]')
      expect(ast.to_selector).to eq('[href^="https"]')
    end

    it 'converts an attribute selector with dash match operator back to string' do
      ast = parser.parse('[lang|="en"]')
      expect(ast.to_selector).to eq('[lang|="en"]')
    end

    it 'converts a pseudo-class selector back to string' do
      ast = parser.parse(':hover')
      expect(ast.to_selector).to eq(':hover')
    end

    it 'converts a pseudo-element selector back to string' do
      ast = parser.parse('::before')
      expect(ast.to_selector).to eq('::before')
    end

    it 'converts a pseudo-function selector back to string' do
      ast = parser.parse(':nth-child(2n+1)')
      expect(ast.to_selector).to eq(':nth-child(2n+1)')
    end

    it 'converts multiple pseudo-classes back to string' do
      ast = parser.parse('a:hover:focus')
      expect(ast.to_selector).to eq('a:hover:focus')
    end

    it 'converts a selector list back to string' do
      ast = parser.parse('div.foo, p.bar')
      expect(ast.to_selector).to eq('div.foo, p.bar')
    end

    it 'converts a complex selector with multiple combinators back to string' do
      ast = parser.parse('div > span + a')
      expect(ast.to_selector).to eq('div > span + a')
    end

    it 'converts a compound selector with attribute back to string' do
      ast = parser.parse('input.form-control[type="text"]')
      expect(ast.to_selector).to eq('input.form-control[type="text"]')
    end
  end

  describe 'tree traversal methods' do
    describe '#ancestors' do
      it 'returns empty array for root node' do
        ast = parser.parse('div')
        expect(ast.ancestors).to eq([])
      end

      it 'returns parent nodes in order' do
        ast = parser.parse('div.myclass')
        class_node = ast.descendants.find { |n| n.type == :class_selector }
        ancestors = class_node.ancestors
        expect(ancestors).not_to be_empty
        expect(ancestors.last).to eq(ast)
      end
    end

    describe '#descendants' do
      it 'accepts a subclass that enumerates its children without exposing the array' do
        list = Class.new(Parselly::Node) do
          def children
            super.each
          end
        end.new(:selector_list)
        first = list.add_child(described_class.new(:id_selector, 'main'))
        last = list.add_child(described_class.new(:type_selector, 'article'))

        expect(list.descendants).to eq([first, last])
        expect(list.specificity).to eq([1, 0, 0])
        expect(list.children.to_a).to eq([first, last])
      end

      it 'keeps breadth-first order on a frozen tree' do
        ast = parser.parse('a.b, #c', freeze: true)

        expect(ast.descendants.map(&:type)).to eq([
          :simple_selector_sequence, :simple_selector_sequence, :type_selector, :class_selector, :id_selector
        ])
        expect(ast.children.first.descendants.map(&:value)).to eq(%w[a b])
      end

      it 'returns empty array when no children' do
        node = Parselly::Node.new(:type_selector, 'div')
        expect(node.descendants).to eq([])
      end

      it 'returns all descendant nodes' do
        ast = parser.parse('div#myid.myclass')
        descendants = ast.descendants
        types = descendants.map(&:type)
        expect(types).to include(:id_selector, :class_selector)
      end

      it 'caches descendants after first call' do
        ast = parser.parse('div#myid.myclass')
        first_call = ast.descendants
        second_call = ast.descendants
        expect(first_call).to be(second_call) # Same object identity
      end

      it 'returns correct descendants after add_child' do
        parent = Parselly::Node.new(:selector_list)
        child1 = Parselly::Node.new(:type_selector, 'div')
        parent.add_child(child1)

        expect(parent.descendants).to eq([child1])

        child2 = Parselly::Node.new(:class_selector, 'myclass')
        parent.add_child(child2)

        expect(parent.descendants).to contain_exactly(child1, child2)
      end

      it 'invalidates cache when structure changes via replace_child' do
        parent = Parselly::Node.new(:selector_list)
        child1 = Parselly::Node.new(:type_selector, 'div')
        parent.add_child(child1)

        first_descendants = parent.descendants
        expect(first_descendants).to eq([child1])

        child2 = Parselly::Node.new(:class_selector, 'myclass')
        parent.replace_child(0, child2)

        expect(parent.descendants).to eq([child2])
        expect(parent.descendants).not_to be(first_descendants) # Different cache
      end

      it 'invalidates ancestor caches when child is added' do
        grandparent = Parselly::Node.new(:selector_list)
        parent = Parselly::Node.new(:selector)
        grandparent.add_child(parent)

        # Cache descendants
        grandparent_descendants = grandparent.descendants
        expect(grandparent_descendants).to eq([parent])

        # Add new child to parent
        child = Parselly::Node.new(:type_selector, 'div')
        parent.add_child(child)

        # Grandparent's cache should be invalidated
        new_grandparent_descendants = grandparent.descendants
        expect(new_grandparent_descendants).to contain_exactly(parent, child)
        expect(new_grandparent_descendants).not_to be(grandparent_descendants)
      end

      it 'invalidates ancestor caches when child is replaced' do
        grandparent = Parselly::Node.new(:selector_list)
        parent = Parselly::Node.new(:selector)
        child1 = Parselly::Node.new(:type_selector, 'div')

        grandparent.add_child(parent)
        parent.add_child(child1)

        # Cache descendants
        grandparent_descendants = grandparent.descendants
        expect(grandparent_descendants).to contain_exactly(parent, child1)

        # Replace child in parent
        child2 = Parselly::Node.new(:class_selector, 'myclass')
        parent.replace_child(0, child2)

        # Grandparent's cache should be invalidated
        new_grandparent_descendants = grandparent.descendants
        expect(new_grandparent_descendants).to contain_exactly(parent, child2)
        expect(new_grandparent_descendants).not_to be(grandparent_descendants)
      end
    end

    describe '#replace_child' do
      it 'returns nil when new_node is nil' do
        parent = Parselly::Node.new(:selector_list)
        child = Parselly::Node.new(:type_selector, 'div')
        parent.add_child(child)

        result = parent.replace_child(0, nil)
        expect(result).to be_nil
        expect(parent.children).to eq([child]) # Child should not be replaced
      end

      it 'returns nil when index is negative' do
        parent = Parselly::Node.new(:selector_list)
        child = Parselly::Node.new(:type_selector, 'div')
        parent.add_child(child)

        new_child = Parselly::Node.new(:class_selector, 'myclass')
        result = parent.replace_child(-1, new_child)
        expect(result).to be_nil
        expect(parent.children).to eq([child]) # Child should not be replaced
      end

      it 'returns nil when index is out of bounds' do
        parent = Parselly::Node.new(:selector_list)
        child = Parselly::Node.new(:type_selector, 'div')
        parent.add_child(child)

        new_child = Parselly::Node.new(:class_selector, 'myclass')
        result = parent.replace_child(10, new_child)
        expect(result).to be_nil
        expect(parent.children).to eq([child]) # Child should not be replaced
      end

      it 'clears parent reference of old child' do
        parent = Parselly::Node.new(:selector_list)
        old_child = Parselly::Node.new(:type_selector, 'div')
        parent.add_child(old_child)

        expect(old_child.parent).to eq(parent)

        new_child = Parselly::Node.new(:class_selector, 'myclass')
        parent.replace_child(0, new_child)

        expect(old_child.parent).to be_nil
        expect(new_child.parent).to eq(parent)
      end

      it 'successfully replaces child at valid index' do
        parent = Parselly::Node.new(:selector_list)
        child1 = Parselly::Node.new(:type_selector, 'div')
        child2 = Parselly::Node.new(:id_selector, 'myid')
        parent.add_child(child1)
        parent.add_child(child2)

        new_child = Parselly::Node.new(:class_selector, 'myclass')
        result = parent.replace_child(0, new_child)

        expect(result).to eq(new_child)
        expect(parent.children).to eq([new_child, child2])
      end
    end

    describe 'mutation helpers' do
      it 'moves children from the backing list when a subclass exposes a sorted view' do
        sorted = Class.new(Parselly::Node) do
          def children
            super.sort_by(&:value).freeze
          end
        end
        source = sorted.new(:selector_list)
        target = described_class.new(:selector_list)
        b, a, c = %w[b a c].map { |name| source.add_child(described_class.new(:type_selector, name)) }
        expect(source.descendants).to eq([a, b, c])
        expect(source.specificity).to eq([0, 0, 1])

        target.add_child(a)
        expect(source.descendants).to eq([b, c])
        target.children = [a, c]
        expect(source.children).to eq([b])
        expect(source.descendants).to eq([b])
        expect([a, b, c].map(&:parent)).to eq([target, source, target])
      end

      context 'with nodes that compare by value' do
        let(:node_class) do
          Class.new(Parselly::Node) do
            def ==(other)
              other.is_a?(self.class) && value == other.value
            end
            alias eql? ==

            def hash
              value.hash
            end
          end
        end

        it 'finds, inserts and removes the intended instance among equal siblings' do
          owner = described_class.new(:root)
          first, second, extra = Array.new(3) { node_class.new(:class_selector, 'a') }
          owner.add_child(first)
          owner.add_child(second)
          expect(first.siblings.first).to equal(second)
          owner.insert_before(second, extra)
          expect(owner.children[1]).to equal(extra)
          expect(owner.remove_child(second)).to equal(second)
          expect(second.parent).to be_nil
          expect(owner.children.first).to equal(first)
          expect(first.parent).to equal(owner)
        end

        it 'moves and reorders equal children from distinct equal parents' do
          left, right, target = Array.new(3) { node_class.new(:root) }
          first, second, third = Array.new(3) { node_class.new(:class_selector, 'a') }
          left.add_child(first)
          left.add_child(second)
          right.add_child(third)
          target.children = [second, third]
          expect(left.children.first).to equal(first)
          expect(first.parent).to equal(left)
          expect(right.children).to be_empty
          target.descendants
          target.children.reverse!
          expect(target.descendants.first).to equal(third)
          expect(second.parent).to equal(target)
          expect(third.parent).to equal(target)
          expect { target.children = [first, first] }.to raise_error(ArgumentError)
        end
      end

      it 'moves a single replacement or insertion while keeping both trees consistent' do
        source = parser.parse('.a.b')
        target = parser.parse('.x.y')
        a, b = source.children.first.children
        items = target.children.first.children
        old = items.last
        source.descendants
        target.descendants

        expect(items.send(:[]=, -1, b)).to equal(b)
        expect(old.parent).to be_nil
        expect(items.insert(-2, a)).to equal(items)
        expect(source.descendants).to eq(source.children)
        expect(target.descendants.map(&:value)).to eq([nil, 'x', 'a', 'b'])
        expect(items.map(&:parent).uniq).to eq(target.children)
        expect { items[0] = a }.to raise_error(ArgumentError)
        expect { items.insert(7, old) }.to raise_error(ArgumentError)
        expect(old.parent).to be_nil
        expect { items[1] = nil }.to raise_error(ArgumentError)
        expect(target.to_selector).to eq('.x.a.b')
      end

      it 'supports single removals without detaching frozen nodes or invalidating unrelated links' do
        root = parser.parse('.a.b.c')
        owner = root.children.first
        first, middle, last = owner.children
        middle.freeze
        root.descendants
        expect { owner.children.delete_at(-2) }.to raise_error(FrozenError)
        expect(owner.children.delete_at(99)).to be_nil
        expect(owner.remove_child(first)).to equal(first)
        expect(owner.children.delete_at(-1)).to equal(last)
        expect { owner.children.pop }.to raise_error(FrozenError)
        expect { owner.children.shift }.to raise_error(FrozenError)
        expect(root.descendants).to eq([owner, middle])
        expect(middle.parent).to equal(owner)
        expect([first, last].map(&:parent)).to eq([nil, nil])
      end

      it 'preserves array semantics for counts, invalid arguments and empty child lists' do
        owner = parser.parse('.a.b.c').children.first
        items = owner.children
        expect { items.delete_at('0') }.to raise_error(TypeError)
        expect { items.pop(-1) }.to raise_error(ArgumentError)
        expect(items.shift(2).map(&:parent)).to eq([nil, nil])
        expect(items.pop(2).map(&:parent)).to eq([nil])
        expect(items.shift).to be_nil
        expect(items.pop).to be_nil
        expect(items.delete_at(0)).to be_nil
      end

      it 'updates parent links and ancestor caches after array edits' do
        ast = parser.parse('.a.b')
        sequence = ast.children.first
        children = sequence.children
        first, last = children
        expect(ast.descendants).to eq([sequence, first, last])

        children.reverse!
        expect(ast.descendants).to eq([sequence, last, first])
        expect(children.shift.parent).to be_nil
        expect(children.pop.parent).to be_nil
        expect(ast.descendants).to eq([sequence])

        children.append(last).prepend(first)
        expect(children.map(&:parent)).to eq([sequence, sequence])
        expect(ast.descendants).to eq([sequence, first, last])
        children.delete_if.each { |child| child == first }
        expect(first.parent).to be_nil
        expect(ast.descendants).to eq([sequence, last])
      end

      it 'moves a live child list without skipping nodes or dropping a self-assignment' do
        source = parser.parse('.a.b.c').children.first
        target = parser.parse('.x').children.first
        removed = target.children.first
        source.descendants
        target.descendants

        target.children = source.children
        target.children = target.children
        expect(removed.parent).to be_nil
        expect(source.descendants).to be_empty
        expect(target.descendants.map(&:value)).to eq(%w[a b c])
        expect(target.children).to all(have_attributes(parent: target))
      end

      it 'validates every replacement before detaching any children' do
        source = parser.parse('.a')
        target = parser.parse('.b')
        incoming = source.children.first
        existing = target.children.first

        expect { target.replace_child(0, 'invalid') }.to raise_error(ArgumentError)
        expect { target.children << false }.to raise_error(ArgumentError)
        expect { target.children.replace([incoming, nil]) }.to raise_error(ArgumentError)
        expect { target.children << existing }.to raise_error(ArgumentError)
        expect(source.children).to eq([incoming])
        expect(incoming.parent).to equal(source)
        expect(target.children).to eq([existing])
        expect(existing.parent).to equal(target)
      end

      it 'does not steal children when an insertion fails' do
        source = parser.parse('.a')
        incoming = source.children.first
        [parser.parse('.b', freeze: true), parser.parse('.b').freeze].each do |target|
          expect { target.add_child(incoming) }.to raise_error(FrozenError)
          expect(source.children).to eq([incoming])
          expect(incoming.parent).to equal(source)
          expect(target.to_selector).to eq('.b')
        end
      end

      it 'treats a copied child list as an independent array' do
        ast = parser.parse('.a.b')
        items = ast.children.dup
        sequence = items.pop
        expect(sequence.parent).to equal(ast)
        expect(ast.children).to eq([sequence])
      end

      it 'rejects non-array replacements before changing the tree' do
        ast = parser.parse('a.b, #c')
        expect { ast.children.replace(nil) }.to raise_error(TypeError)
        expect { ast.children.replace(ast.children.last) }.to raise_error(TypeError)
        expect(ast.to_selector).to eq('a.b, #c')
        expect(ast.children).to all(have_attributes(parent: ast))
      end

      it 'gives duplicated nodes their own children and parent links' do
        ast = parser.parse('.item')
        sequence = ast.children.first
        sequence.descendants
        copy = sequence.dup
        expect(copy.parent).to be_nil
        expect(copy.children.first.parent).to equal(copy)
        expect(copy.descendants).to eq(copy.children)
        copy.children.clear
        expect(ast.to_selector).to eq('.item')
      end

      it 'rejects self-links and ancestor cycles before changing either tree' do
        ast = parser.parse('.a')
        sequence = ast.children.first
        expect { ast.add_child(ast) }.to raise_error(ArgumentError)
        expect { sequence.add_child(ast) }.to raise_error(ArgumentError)
        expect(ast.parent).to be_nil
        expect(sequence.parent).to equal(ast)
        expect(ast.to_selector).to eq('.a')
      end

      it 'keeps the child lists in sync when assigning parent directly' do
        left = parser.parse('.a.b').children.first
        right = parser.parse('.c').children.first
        child = left.children.last
        left.descendants
        right.descendants
        child.parent = right
        expect(left.descendants.map(&:value)).to eq(['a'])
        expect(right.descendants.map(&:value)).to eq(%w[c b])
        expect { right.parent = child }.to raise_error(ArgumentError)
        expect { child.parent = 'bad' }.to raise_error(ArgumentError)
        child.parent = nil
        expect(right.to_selector).to eq('.c')
        expect(child.parent).to be_nil
      end

      it 'protects the contents and source positions of a frozen tree' do
        ast = parser.parse('svg|a.item[data-state="on" i]', freeze: true)
        expect { ast.classes.first << 's' }.to raise_error(FrozenError)
        expect { ast.position[:line] = 10 }.to raise_error(FrozenError)
        expect { ast.attribute_selectors.first[:raw_value].clear }.to raise_error(FrozenError)
        expect { ast.type_selectors.first[:namespace].clear }.to raise_error(FrozenError)
      end

      it 'allows in-place edits on a deep copy without changing the original' do
        source = 'svg|a.item[data-state="on" i]'
        ast = parser.parse(source)
        copy = ast.deep_dup
        copy.classes.first.upcase!
        copy.type_selectors.first[:namespace].replace('math')
        copy.attribute_selectors.first[:raw_value].clear
        copy.position[:line] = 10

        expect(ast.to_selector).to eq(source)
        expect(ast.to_selector(mode: :preserve)).to eq(source)
        expect(ast.position[:line]).to eq(1)
        expect(copy.to_selector).to eq('math|a.ITEM[data-state="on" i]')
        expect(copy.find_all(:class_selector).first.ancestors.last).to equal(copy)
      end

      it 'returns editable nodes when duplicating a frozen tree' do
        ast = parser.parse('.a', freeze: true)
        copy = ast.dup_tree
        copy.classes.first << 'b'
        expect(copy.to_selector).to eq('.ab')
        expect(ast.to_selector).to eq('.a')
      end

      it 'keeps positions independent when either tree reads them first' do
        ast = parser.parse("あ,\r\n.b")
        copy = ast.deep_dup
        copy.children.last.position[:line] = 99
        ast.children.first.position[:offset] = 8

        expect(ast.children.last.position[:line]).to eq(2)
        expect(copy.children.first.position[:offset]).to eq(0)
        expect(copy.children.map(&:source_range)).to eq([0...3, 6...8])
      end

      it 'preserves source ranges without changing how subclasses are constructed' do
        subclass = Class.new(Parselly::Node) do
          def initialize(type, value = nil, position = {}, **options)
            raise ArgumentError unless position.is_a?(Hash)

            super
          end
        end
        node = subclass.new(:class_selector, 'x', { offset: 2, end_offset: 4 })
        node.position[:offset] = 9
        copy = node.deep_dup
        expect(copy).to be_a(subclass)
        expect(copy.position[:offset]).to eq(9)
        expect(copy.source_range).to eq(2...4)

        node.position = Parselly::Lexer.new('abc', compact_positions: true).tokenize.first.position
        expect(node.deep_dup.position[:column]).to eq(1)
      end

      it 'does not infer an original range from a later position assignment when copying' do
        node = Parselly::Node.new(:type_selector, 'x')
        node.position = { offset: 4, end_offset: 5 }
        expect(node.source_range).to be_nil
        expect(node.deep_dup.source_range).to be_nil
      end

      it 'keeps parent links and descendant cache valid for direct children mutation' do
        parent = Parselly::Node.new(:selector_list)
        child = Parselly::Node.new(:type_selector, 'div')

        expect(parent.descendants).to eq([])
        parent.children << child

        expect(child.parent).to eq(parent)
        expect(parent.descendants).to eq([child])
      end

      it 'supports insert and remove helpers' do
        parent = Parselly::Node.new(:selector_list)
        first = Parselly::Node.new(:type_selector, 'div')
        second = Parselly::Node.new(:class_selector, 'foo')
        third = Parselly::Node.new(:id_selector, 'bar')

        parent.add_child(first)
        parent.insert_after(first, third)
        parent.insert_before(third, second)

        expect(parent.children).to eq([first, second, third])
        removed = parent.remove_child(second)
        expect(removed.parent).to be_nil
        expect(parent.children).to eq([first, third])
      end

      it 'duplicates and freezes trees' do
        ast = parser.parse('div.foo')
        duplicate = ast.deep_dup

        expect(duplicate).not_to equal(ast)
        expect(duplicate.to_selector).to eq(ast.to_selector)

        ast.freeze_tree
        expect(ast).to be_frozen
        expect(ast.children).to be_frozen
      end
    end


    describe '#siblings' do
      it 'returns empty array when no parent' do
        node = Parselly::Node.new(:type_selector, 'div')
        expect(node.siblings).to eq([])
      end

      it 'returns sibling nodes excluding self' do
        parent = Parselly::Node.new(:selector_list)
        child1 = Parselly::Node.new(:type_selector, 'div')
        child2 = Parselly::Node.new(:class_selector, 'myclass')
        parent.add_child(child1)
        parent.add_child(child2)

        expect(child1.siblings).to eq([child2])
        expect(child2.siblings).to eq([child1])
      end
    end
  end
end
