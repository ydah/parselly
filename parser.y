class Parselly::Parser
  expect 0
  error_on_expect_mismatch
  token IDENT STRING BAD_STRING NUMBER OF LANG IDENT_FUNCTION PART MODIFIER
        HASH DOT STAR
        LBRACKET RBRACKET
        LPAREN RPAREN
        COLON COMMA
        CHILD ADJACENT SIBLING DESCENDANT COLUMN
        EQUAL INCLUDES DASHMATCH
        PREFIXMATCH SUFFIXMATCH SUBSTRINGMATCH
        MINUS PIPE SIGN NTH_IDENT NTH_OFFSET RELATIVE_START

rule
  selector_input
    : selector_list
    | RELATIVE_START relative_selector_list
      { result = val[1] }
    ;

  selector_list
    : complex_selector (COMMA complex_selector)*
      { result = selector_list_node(val[0], val[1]) }
    ;

  complex_selector
    : compound_selector (combinator compound_selector)*
      {
        result = val[0]
        val[1].each do |combinator, right|
          node = Node.new(:selector, nil, result.position, source_end_offset: right.source_end_offset)
          node.add_child(result)
          node.add_child(combinator || descendant_node(result, right))
          node.add_child(right)
          result = node
        end
      }
    ;

  combinator
    : explicit_combinator
    | DESCENDANT
      { result = nil }
    ;

  explicit_combinator
    : CHILD
      { result = Node.new(:child_combinator, '>', val[0].position) }
    | ADJACENT
      { result = Node.new(:adjacent_combinator, '+', val[0].position) }
    | SIBLING
      { result = Node.new(:sibling_combinator, '~', val[0].position) }
    | COLUMN
      { result = Node.new(:column_combinator, '||', val[0].position) }
    ;

  compound_selector
    : simple_selector_head simple_selector_tail
      {
        last = val[1].last || val[0]
        result = Node.new(:simple_selector_sequence, nil, val[0].position, source_end_offset: last.source_end_offset)
        result.add_child(val[0])
        val[1].each { |sel| result.add_child(sel) } unless val[1].empty?
      }
    ;

  simple_selector_head
    : type_selector
      { result = val[0] }
    | subclass_selector
      { result = val[0] }
    ;

  simple_selector_tail
    : subclass_selector*
      { result = val[0] }
    ;

  type_selector
    : IDENT
      { result = Node.new(:type_selector, val[0].value, val[0].position, raw_value: val[0].raw) }
    | STAR
      { result = Node.new(:universal_selector, '*', val[0].position) }
    | IDENT PIPE IDENT
      {
        result = Node.new(
          :type_selector,
          val[2].value,
          val[0].position,
          source_end_offset: val.last.position[:end_offset],
          raw_value: "#{val[0].raw}|#{val[2].raw}",
          namespace: val[0].value
        )
      }
    | STAR PIPE IDENT
      {
        result = Node.new(
          :type_selector,
          val[2].value,
          val[0].position,
          source_end_offset: val.last.position[:end_offset],
          raw_value: "*|#{val[2].raw}",
          namespace: '*'
        )
      }
    | PIPE IDENT
      {
        result = Node.new(
          :type_selector,
          val[1].value,
          val[0].position,
          source_end_offset: val.last.position[:end_offset],
          raw_value: "|#{val[1].raw}",
          namespace: ''
        )
      }
    | IDENT PIPE STAR
      {
        result = Node.new(
          :universal_selector,
          '*',
          val[0].position,
          source_end_offset: val.last.position[:end_offset],
          raw_value: "#{val[0].raw}|*",
          namespace: val[0].value
        )
      }
    | STAR PIPE STAR
      {
        result = Node.new(
          :universal_selector,
          '*',
          val[0].position,
          source_end_offset: val.last.position[:end_offset],
          raw_value: '*|*',
          namespace: '*'
        )
      }
    | PIPE STAR
      {
        result = Node.new(
          :universal_selector,
          '*',
          val[0].position,
          source_end_offset: val.last.position[:end_offset],
          raw_value: '|*',
          namespace: ''
        )
      }
    ;

  subclass_selector
    : id_selector
      { result = val[0] }
    | class_selector
      { result = val[0] }
    | attribute_selector
      { result = val[0] }
    | pseudo_class_selector
      { result = val[0] }
    | pseudo_element_selector
      { result = val[0] }
    ;

  id_selector
    : HASH IDENT
      { result = prefixed_node(:id_selector, val, val[1]) }
    ;

  class_selector
    : DOT IDENT
      { result = prefixed_node(:class_selector, val, val[1]) }
    ;

  attribute_selector
    : LBRACKET attribute_name RBRACKET
      {
        result = Node.new(
          :attribute_selector,
          val[1].value,
          val[0].position,
          source_end_offset: val.last.position[:end_offset],
          raw_value: val[1].raw_value,
          namespace: val[1].namespace
        )
      }
    | LBRACKET attribute_name attr_matcher attribute_value attr_modifier RBRACKET
      {
        result = Node.new(:attribute_selector, nil, val[0].position, modifier: val[4],
                          source_end_offset: val.last.position[:end_offset])
        result.add_child(val[1])
        result.add_child(val[2])
        result.add_child(val[3])
      }
    ;

  attribute_name
    : IDENT
      {
        result = Node.new(:attribute, val[0].value, val[0].position, raw_value: val[0].raw)
      }
    | IDENT PIPE IDENT
      {
        result = Node.new(
          :attribute,
          val[2].value,
          val[0].position,
          source_end_offset: val.last.position[:end_offset],
          raw_value: "#{val[0].raw}|#{val[2].raw}",
          namespace: val[0].value
        )
      }
    | STAR PIPE IDENT
      {
        result = Node.new(
          :attribute,
          val[2].value,
          val[0].position,
          source_end_offset: val.last.position[:end_offset],
          raw_value: "*|#{val[2].raw}",
          namespace: '*'
        )
      }
    | PIPE IDENT
      {
        result = Node.new(
          :attribute,
          val[1].value,
          val[0].position,
          source_end_offset: val.last.position[:end_offset],
          raw_value: "|#{val[1].raw}",
          namespace: ''
        )
      }
    ;

  attr_matcher
    : EQUAL
      { result = Node.new(:equal_operator, '=', val[0].position) }
    | INCLUDES
      { result = Node.new(:includes_operator, '~=', val[0].position) }
    | DASHMATCH
      { result = Node.new(:dashmatch_operator, '|=', val[0].position) }
    | PREFIXMATCH
      { result = Node.new(:prefixmatch_operator, '^=', val[0].position) }
    | SUFFIXMATCH
      { result = Node.new(:suffixmatch_operator, '$=', val[0].position) }
    | SUBSTRINGMATCH
      { result = Node.new(:substringmatch_operator, '*=', val[0].position) }
    ;

  attribute_value
    : STRING
      { result = Node.new(:value, val[0].value, val[0].position, raw_value: val[0].raw, quote: val[0].quote) }
    | IDENT
      { result = Node.new(:value, val[0].value, val[0].position, raw_value: val[0].raw) }
    | NUMBER
      { result = Node.new(:value, val[0].value, val[0].position, raw_value: val[0].raw) }
    ;

  attr_modifier
    :
      { result = nil }
    | MODIFIER
      { result = attribute_modifier_value(val[0]) }
    ;

  pseudo_class_selector
    : COLON IDENT
      {
        name = val[1].value
        node_type = LEGACY_PSEUDO_ELEMENT_NAMES.include?(pseudo_name(name)) ? :pseudo_element : :pseudo_class
        result = prefixed_node(node_type, val, val[1], ':')
      }
    | COLON IDENT LPAREN any_value RPAREN
      {
        fn = prefixed_node(:pseudo_function, val, val[1], ':')
        fn.add_child(val[3])
        validate_pseudo_function!(fn)
        result = fn
      }
    | COLON LANG LPAREN language_range (COMMA language_range)* RPAREN
      {
        result = prefixed_node(:pseudo_function, val, val[1], ':')
        result.add_child(argument_node(val[3]))
        val[4].each { |pair| result.add_child(argument_node(pair[1])) }
      }
    | COLON IDENT_FUNCTION LPAREN IDENT RPAREN
      {
        result = prefixed_node(:pseudo_function, val, val[1], ':')
        result.add_child(argument_node(val[3]))
      }
    ;

  language_range
    : IDENT
    | STRING
    ;

  pseudo_element_selector
    : COLON COLON IDENT
      { result = prefixed_node(:pseudo_element, val, val[2], '::') }
    | COLON COLON IDENT LPAREN any_value RPAREN
      {
        fn = prefixed_node(:pseudo_element_function, val, val[2], '::')
        fn.add_child(val[4])
        validate_compound_argument!(fn) if pseudo_name(fn.value) == 'slotted'
        result = fn
      }
    | COLON COLON PART LPAREN IDENT (DESCENDANT IDENT)* RPAREN
      {
        result = prefixed_node(:pseudo_element_function, val, val[2], '::')
        result.add_child(argument_node(val[4]))
        val[5].each { |pair| result.add_child(argument_node(pair[1])) }
      }
    ;

  any_value
    : nth_of_value
      { result = val[0] }
    | STRING
      { result = argument_node(val[0]) }
    | an_plus_b
      { result = val[0] }
    | relative_selector_list
      { result = val[0] }
    ;

  nth_of_value
    : an_plus_b OF selector_list
      {
        result = Node.new(:nth_selector_argument, nil, val[0].position, source_end_offset: val[2].source_end_offset)
        result.add_child(val[0])
        result.add_child(val[2])
      }
    ;

  an_plus_b
    : nth_integer
      { result = an_plus_b_node(val[0]) }
    | nth_integer IDENT nth_offset?
      { result = an_plus_b_node(val) }
    | NTH_IDENT nth_offset?
      { result = an_plus_b_node(val) }
    | SIGN IDENT nth_offset?
      { result = an_plus_b_node(val) }
    | IDENT nth_offset
      { result = an_plus_b_node(val) }
    ;

  nth_integer
    : NUMBER
      { result = val }
    | SIGN NUMBER
      { result = val }
    ;

  nth_offset
    : SIGN NUMBER
      { result = val }
    | NTH_OFFSET
      { result = val }
    ;

  relative_selector_list
    : relative_selector (COMMA relative_selector)*
      { result = selector_list_node(val[0], val[1]) }
    ;

  relative_selector
    : complex_selector
      { result = val[0] }
    | explicit_combinator complex_selector
      {
        result = Node.new(:selector, nil, val[0].position, source_end_offset: val[1].source_end_offset)
        result.add_child(val[0])
        result.add_child(val[1])
      }
    ;

end

---- header
require 'set'

---- inner
CAN_END_COMPOUND = Set[:IDENT, :STAR, :RPAREN, :RBRACKET, :NUMBER].freeze
SIGNIFICANT_SPACE_BEFORE = Set[:IDENT, :STAR, :DOT, :HASH, :LBRACKET, :COLON, :PIPE, :LPAREN].freeze
SIGNIFICANT_SPACE_AFTER = (CAN_END_COMPOUND | [:DOT, :HASH, :COLON, :PIPE, :LANG, :IDENT_FUNCTION, :PART]).freeze
NTH_PSEUDO_NAMES = Set['nth-child', 'nth-last-child', 'nth-of-type', 'nth-last-of-type', 'nth-col', 'nth-last-col'].freeze
AN_PLUS_B_REGEX = /\A(?:even|odd|[+-]?(?:\d*n(?:[+-]\d+)?|\d+))\z/i.freeze
LEGACY_PSEUDO_ELEMENT_NAMES = Set['before', 'after', 'first-line', 'first-letter'].freeze
ATTRIBUTE_MODIFIERS = Set['i', 's'].freeze

def parse(input, tolerant: false, relative: false, max_length: nil, max_tokens: nil, max_depth: nil, freeze: false)
  @relative = relative
  @max_depth = max_depth

  unless input.is_a?(String)
    raise Parselly::ParseError, parse_error('Input must be a String', { line: 1, column: 1, offset: 0 })
  end

  if max_length && input.length > max_length
    raise Parselly::ParseError, parse_error("Input exceeds max_length #{max_length}", { line: 1, column: 1, offset: 0 })
  end

  @tokens = Parselly::Lexer.new(input, max_tokens: max_tokens).tokenize(tolerant: tolerant)
  preprocess_tokens!
  errors = [] if tolerant
  ast = tolerant ? parse_with_recovery(errors) : parse_from_tokens(@tokens)
  ast.freeze_tree if ast && freeze
  tolerant ? Parselly::ParseResult.new(ast, errors) : ast
rescue Parselly::ParseError => e
  raise unless tolerant

  Parselly::ParseResult.new(nil, [e.error])
ensure
  @tokens = nil
end

def parse_with_recovery(errors)
  parse_from_tokens(@tokens)
rescue Parselly::ParseError => e
  separators = []
  depth = 0
  @tokens.each_with_index do |token, index|
    case token.type
    when :LPAREN then depth += 1
    when :RPAREN then depth -= 1 if depth.positive?
    when :COMMA then separators << index if depth.zero?
    end
  end
  return recover_selector_list(separators, errors) unless separators.empty?

  errors << e.error
  parse_partial_ast(e.error[:offset]) if e.is_a?(Parselly::SyntaxError)
end

def recover_selector_list(separators, errors)
  selectors = []
  start = 0
  separators << @tokens.length - 1
  separators.each do |index|
    segment = @tokens[start...index]
    segment << Parselly::Lexer::Token.new(type: false, position: @tokens[index].position)
    start = index + 1
    begin
      parsed = parse_from_tokens(segment)
      selectors << parsed.children.first
    rescue Parselly::ParseError => e
      errors << e.error
    end
  end
  return if selectors.empty?

  result = Node.new(:selector_list, nil, selectors.first.position, source_end_offset: selectors.last.source_end_offset)
  selectors.each { |selector| result.add_child(selector) }
  result
end

def parse_partial_ast(offset)
  depth = 0
  limit = nil
  @tokens.each_with_index do |token, index|
    break if token.position[:offset] >= offset

    case token.type
    when :LPAREN, :LBRACKET then depth += 1
    when :RPAREN, :RBRACKET then depth -= 1
    end
    next unless depth.zero? && CAN_END_COMPOUND.include?(token.type)
    if token.type == :IDENT && @tokens[index - 1].type == :COLON
      following = index + 1
      following += 1 if @tokens[following].type == :DESCENDANT
      next if @tokens[following].type == :LPAREN
    end

    limit = index + 1
  end
  parse_from_tokens(@tokens.first(limit) << @tokens.last) if limit
rescue Parselly::ParseError
  nil
end

def parse_from_tokens(tokens)
  original_tokens = @tokens
  @tokens = tokens
  @index = @relative ? -1 : 0
  @current_position = { line: 1, column: 1, offset: 0 }
  ast = do_parse
  validate_max_depth!(ast) if @max_depth
  ast
ensure
  @tokens = original_tokens
end

def parse_error(message, position)
  {
    message: message,
    line: position[:line],
    column: position[:column],
    offset: position[:offset]
  }.tap do |error|
    error[:end_line] = position[:end_line] if position.key?(:end_line)
    error[:end_column] = position[:end_column] if position.key?(:end_column)
    error[:end_offset] = position[:end_offset] if position.key?(:end_offset)
  end
end

def selector_list_node(first, rest)
  last = rest.empty? ? first : rest.last[1]
  list = Node.new(:selector_list, nil, first.position, source_end_offset: last.source_end_offset)
  list.add_child(first)
  rest.each { |pair| list.add_child(pair[1]) }
  list
end

def descendant_node(left, right)
  Node.new(:descendant_combinator, ' ', right.position,
           source_start_offset: left.source_end_offset, source_end_offset: right.source_start_offset)
end

def prefixed_node(type, tokens, name, prefix = nil)
  Node.new(type, name.value, tokens.first.position, source_end_offset: tokens.last.position[:end_offset],
           raw_value: name.raw, prefix: prefix)
end

def an_plus_b_node(terms)
  first = terms.first
  first = first.first if first.is_a?(Array)
  last = terms.last || terms[-2]
  last = last.last if last.is_a?(Array)
  Node.new(:an_plus_b, terms.join, first.position, source_end_offset: last.position[:end_offset])
end

def argument_node(token)
  quote = token.quote if token.respond_to?(:quote)
  Node.new(:argument, token.value, token.position, raw_value: token.raw, quote: quote)
end

def pseudo_name(name)
  name.to_s.downcase
end

def attribute_modifier_value(token)
  modifier = token.value.to_s
  normalized_modifier = modifier.downcase
  return normalized_modifier if ATTRIBUTE_MODIFIERS.include?(normalized_modifier)

  raise_syntax_error("Parse error: invalid attribute modifier '#{modifier}'", token.position)
end

def raise_syntax_error(message, position)
  raise Parselly::SyntaxError, parse_error(message, position)
end

def preprocess_tokens!
  return if @tokens.size <= 1

  tokens = []
  previous = nil
  nth_name = nil
  @tokens.each_with_index do |token, index|
    case token.type
    when :LPAREN
      name = pseudo_name(previous.value) if previous&.type == :IDENT
      if tokens[-2]&.type == :COLON
        if tokens[-3]&.type == :COLON
          previous.type = :PART if name == 'part'
        elsif name == 'lang'
          previous.type = :LANG
        elsif name == 'dir' || name == 'state'
          previous.type = :IDENT_FUNCTION
        end
      end
      nth_name = NTH_PSEUDO_NAMES.include?(name) ? name : nil
    when :RPAREN
      nth_name = nil
    when :ADJACENT, :MINUS
      if nth_name && previous.type == :LPAREN
        token.type = :SIGN unless token_gap?(token, @tokens[index + 1])
      elsif token.type == :MINUS || @tokens[index + 1].type == :NUMBER
        token.type = :SIGN
      end
    when :NUMBER
      if nth_name && /\A-?n-\z/i.match?(previous.value.to_s)
        token.type = :NTH_OFFSET
      end
    when :IDENT
      if @tokens[index + 1].type == :RBRACKET && follows_attribute_value?(previous, token)
        token.type = :MODIFIER
      elsif nth_name && previous.type == :LPAREN
        token.type = :NTH_IDENT
      elsif nth_name && token.value.to_s.casecmp?('of') && %w[nth-child nth-last-child].include?(nth_name) &&
            token_gap?(previous, token) && token_gap?(token, @tokens[index + 1])
        token.type = :OF
        nth_name = nil
      end
    end

    if previous && token_gap?(previous, token) &&
       SIGNIFICANT_SPACE_AFTER.include?(previous.type) && SIGNIFICANT_SPACE_BEFORE.include?(token.type)
      tokens << Parselly::Lexer::Token.new(type: :DESCENDANT, value: ' ', position: token.position)
    end
    tokens << token
    previous = token
  end
  @tokens = tokens
end

def follows_attribute_value?(previous, token)
  case previous&.type
  when :STRING then true
  when :IDENT, :NUMBER then token_gap?(previous, token)
  end
end

def token_gap?(current, next_tok)
  next_tok.position[:offset] > current.position[:end_offset]
end

def validate_pseudo_function!(node)
  name = pseudo_name(node.value)
  argument = node.children.first
  case name
  when 'is', 'where', 'not', 'has'
    invalid_argument!(node, argument) unless argument.selector_list?
    if name == 'has'
      argument.each do |child|
        if pseudo_element?(child) || (child.type == :pseudo_function && pseudo_name(child.value) == 'has')
          invalid_argument!(node, child)
        end
      end
    else
      argument.children.each do |selector|
        invalid_argument!(node, selector) if relative_selector?(selector)
      end
    end
  when 'host', 'host-context'
    validate_compound_argument!(node)
  else
    return unless NTH_PSEUDO_NAMES.include?(name)

    index = argument.type == :nth_selector_argument ? argument.children.first : argument
    invalid_argument!(node, index) unless index.type == :an_plus_b && AN_PLUS_B_REGEX.match?(index.value)
  end
end

def invalid_argument!(node, argument)
  raise_syntax_error("Parse error: invalid argument for #{node.prefix}#{node.value}()", argument.position)
end

def pseudo_element?(node)
  node.type == :pseudo_element || node.type == :pseudo_element_function
end

def relative_selector?(node)
  node.type == :selector && Node::COMBINATOR_TYPES.key?(node.children.first.type)
end

def validate_compound_argument!(node)
  argument = node.children.first
  invalid_argument!(node, argument) unless argument.selector_list?
  invalid_argument!(node, argument.children[1]) if argument.children.size > 1

  sequence = argument.children.first
  invalid_argument!(node, sequence) unless sequence.type == :simple_selector_sequence
  sequence.children.each { |child| invalid_argument!(node, child) if pseudo_element?(child) }
end

def validate_max_depth!(node)
  stack = [[node, 1]]

  until stack.empty?
    current, depth = stack.pop
    if depth > @max_depth
      raise Parselly::ParseError, parse_error(
        "Input exceeds max_depth #{@max_depth}",
        current.position
      )
    end
    current.children.each { |child| stack << [child, depth + 1] }
  end
end

def next_token
  if @index == -1
    @index = 0
    return [:RELATIVE_START, nil]
  end

  token = @tokens[@index]
  return [false, nil] unless token

  @index += 1
  @current_position = token.position
  value = token.value
  case token.type
  when :INVALID
    raise Parselly::LexError, value
  when :NUMBER, :SIGN, :NTH_OFFSET
    value = Parselly::Lexer::TokenValue.new(value: value, raw: value, position: token.position)
  else
    value = token unless value.respond_to?(:position)
  end
  [token.type, value]
end

def on_error(token_id, val, vstack)
  token_name = token_to_str(token_id) || '?'
  pos = @current_position || { line: '?', column: '?' }
  raise_syntax_error("Parse error: unexpected #{token_name} '#{val&.value}' at #{pos[:line]}:#{pos[:column]}", pos)
end
