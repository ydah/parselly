class Parselly::Parser
  expect 0
  error_on_expect_mismatch
  token IDENT STRING BAD_STRING NUMBER OF LANG IDENT_FUNCTION PART MODIFIER
        NAMED_ELEMENT TRANSITION_ELEMENT TRANSITION_TYPE HEADING
        HASH DOT STAR AMPERSAND
        LBRACKET RBRACKET
        LPAREN RPAREN
        COLON COMMA
        CHILD ADJACENT SIBLING DESCENDANT COLUMN
        EQUAL INCLUDES DASHMATCH
        PREFIXMATCH SUFFIXMATCH SUBSTRINGMATCH
        MINUS PIPE SIGN NTH_IDENT NTH_OFFSET RELATIVE_START

rule
  selector_input
    : selector_prefix complex_selector
      { result = val[1] }
    | RELATIVE_START relative_prefix relative_selector
      { result = val[2] }
    ;

  selector_prefix
    :
    | selector_prefix complex_selector COMMA
      { @completed_selectors << val[1] }
    ;

  relative_prefix
    :
    | relative_prefix relative_selector COMMA
      { @completed_selectors << val[1] }
    ;

  complex_selectors
    : complex_selector
      { result = [val[0]] }
    | complex_selectors COMMA complex_selector
      { result = val[0] << val[2] }
    ;

  complex_selector
    : compound_selector (combinator compound_selector)*
      {
        result = val[0]
        val[1].each do |combinator, right|
          node = Node.new(:selector, nil, result, right.source_end_offset)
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
        result = Node.new(:simple_selector_sequence, nil, val[0], last.source_end_offset)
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
    | namespace_prefix IDENT
      { result = qualified_name_node(:type_selector, val[0], val[1]) }
    | namespace_prefix STAR
      { result = qualified_name_node(:universal_selector, val[0], val[1]) }
    ;

  namespace_prefix
    : IDENT PIPE
    | STAR PIPE
    | PIPE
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
    | AMPERSAND
      { result = Node.new(:nesting_selector, '&', val[0].position) }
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
          val.last.position[:end_offset],
          raw_value: val[1].raw_value,
          namespace: val[1].namespace
        )
      }
    | LBRACKET attribute_name attr_matcher attribute_value attr_modifier RBRACKET
      {
        result = Node.new(:attribute_selector, nil, val[0].position, val.last.position[:end_offset], modifier: val[4])
        result.add_child(val[1])
        result.add_child(val[2])
        result.add_child(val[3])
      }
    ;

  attribute_name
    : IDENT
      { result = Node.new(:attribute, val[0].value, val[0].position, raw_value: val[0].raw) }
    | namespace_prefix IDENT
      { result = qualified_name_node(:attribute, val[0], val[1]) }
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
      { result = bare_pseudo_node(val, ':') }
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
    | COLON TRANSITION_TYPE LPAREN wildcard_argument RPAREN
      {
        result = prefixed_node(:pseudo_function, val, val[1], ':')
        result.add_child(val[3])
      }
    | COLON TRANSITION_TYPE LPAREN transition_type (COMMA transition_type)* RPAREN
      {
        result = prefixed_node(:pseudo_function, val, val[1], ':')
        result.add_child(val[3])
        val[4].each { |pair| result.add_child(pair[1]) }
      }
    | COLON HEADING LPAREN heading_level (COMMA heading_level)* RPAREN
      {
        result = prefixed_node(:pseudo_function, val, val[1], ':')
        result.add_child(val[3])
        val[4].each { |pair| result.add_child(pair[1]) }
      }
    ;

  heading_level
    : signed_number
      {
        first = val[0].first
        number = val[0].last
        if number.value.include?('.') || token_gap?(first, number)
          raise_syntax_error('Parse error: expected an integer heading level', number.position)
        end
        level = val[0].join
        result = Node.new(:integer_argument, level, first.position, number.position[:end_offset], raw_value: level.dup)
      }
    ;

  language_range
    : IDENT
    | STRING
    ;

  pseudo_element_selector
    : COLON COLON IDENT
      { result = bare_pseudo_node(val, '::') }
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
    | COLON COLON NAMED_ELEMENT LPAREN name_argument RPAREN
      {
        result = prefixed_node(:pseudo_element_function, val, val[2], '::')
        result.add_child(val[4])
      }
    | COLON COLON TRANSITION_ELEMENT LPAREN transition_arguments RPAREN
      {
        result = prefixed_node(:pseudo_element_function, val, val[2], '::')
        val[4].each { |arg| result.add_child(arg) }
      }
    ;

  name_argument
    : IDENT
      { result = argument_node(custom_ident(val[0])) }
    | wildcard_argument
    ;

  wildcard_argument
    : STAR
      { result = Node.new(:wildcard_argument, '*', val[0].position) }
    ;

  transition_type
    : IDENT
      { result = argument_node(custom_ident(val[0], transition_type: true)) }
    ;

  transition_arguments
    : name_argument transition_class*
      { result = val[1].unshift(val[0]) }
    | transition_class+
    ;

  transition_class
    : DOT IDENT
      { result = prefixed_node(:argument, val, custom_ident(val[1]), '.') }
    ;

  any_value
    : nth_of_value
      { result = val[0] }
    | STRING
      { result = argument_node(val[0]) }
    | an_plus_b
      { result = val[0] }
    | relative_selectors
      { result = selector_list_node(val[0]) }
    ;

  nth_of_value
    : an_plus_b OF complex_selectors
      {
        result = Node.new(:nth_selector_argument, nil, val[0], val[2].last.source_end_offset)
        result.add_child(val[0])
        result.add_child(selector_list_node(val[2]))
      }
    ;

  an_plus_b
    : signed_number
      { result = an_plus_b_node(val[0]) }
    | signed_number IDENT nth_offset?
      { result = an_plus_b_node(val) }
    | NTH_IDENT nth_offset?
      { result = an_plus_b_node(val) }
    | SIGN IDENT nth_offset?
      { result = an_plus_b_node(val) }
    | IDENT nth_offset
      { result = an_plus_b_node(val) }
    ;

  signed_number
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

  relative_selectors
    : relative_selector
      { result = [val[0]] }
    | relative_selectors COMMA relative_selector
      { result = val[0] << val[2] }
    ;

  relative_selector
    : complex_selector
      { result = val[0] }
    | explicit_combinator complex_selector
      {
        result = Node.new(:selector, nil, val[0], val[1].source_end_offset)
        result.add_child(val[0])
        result.add_child(val[1])
      }
    ;

end

---- header
require 'set'

---- inner
CAN_END_COMPOUND = Set[:IDENT, :STAR, :AMPERSAND, :RPAREN, :RBRACKET, :NUMBER].freeze
SIGNIFICANT_SPACE_BEFORE = Set[:IDENT, :STAR, :AMPERSAND, :DOT, :HASH, :LBRACKET, :COLON, :PIPE, :LPAREN].freeze
PSEUDO_CLASS_FUNCTIONS = {
  'lang' => :LANG, 'dir' => :IDENT_FUNCTION, 'state' => :IDENT_FUNCTION,
  'active-view-transition-type' => :TRANSITION_TYPE, 'heading' => :HEADING
}.freeze
PSEUDO_ELEMENT_FUNCTIONS = {
  'part' => :PART, 'highlight' => :NAMED_ELEMENT, 'view-transition-group-children' => :NAMED_ELEMENT,
  'view-transition-group' => :TRANSITION_ELEMENT, 'view-transition-image-pair' => :TRANSITION_ELEMENT,
  'view-transition-old' => :TRANSITION_ELEMENT, 'view-transition-new' => :TRANSITION_ELEMENT
}.freeze
SIGNIFICANT_SPACE_AFTER = (CAN_END_COMPOUND | [:DOT, :HASH, :COLON, :PIPE] |
                           PSEUDO_CLASS_FUNCTIONS.values | PSEUDO_ELEMENT_FUNCTIONS.values).freeze
RESERVED_IDENTS = Set['default', 'inherit', 'initial', 'unset', 'revert', 'revert-layer', 'revert-rule'].freeze
NTH_PSEUDO_NAMES = Set['nth-child', 'nth-last-child', 'nth-of-type', 'nth-last-of-type', 'nth-col', 'nth-last-col'].freeze
FUNCTION_ONLY_CLASSES = (NTH_PSEUDO_NAMES | %w[is where not has host-context] |
                         (PSEUDO_CLASS_FUNCTIONS.keys - ['heading'])).freeze
FUNCTION_ONLY_ELEMENTS = Set.new(PSEUDO_ELEMENT_FUNCTIONS.keys + ['slotted']).freeze
AN_PLUS_B_REGEX = /\A(?:even|odd|[+-]?(?:\d*n(?:[+-]\d+)?|\d+))\z/i.freeze
LEGACY_PSEUDO_ELEMENT_NAMES = Set['before', 'after', 'first-line', 'first-letter'].freeze
ATTRIBUTE_MODIFIERS = Set['i', 's'].freeze

def parse(input, tolerant: false, relative: false, nesting: false,
          max_length: nil, max_tokens: nil, max_depth: nil, freeze: false)
  @relative = relative || nesting
  @max_depth = max_depth

  unless input.is_a?(String)
    raise Parselly::ParseError, parse_error('Input must be a String', { line: 1, column: 1, offset: 0 })
  end

  if max_length && input.length > max_length
    raise Parselly::ParseError, parse_error("Input exceeds max_length #{max_length}", { line: 1, column: 1, offset: 0 })
  end

  lexer = Parselly::Lexer.new(input, max_tokens: max_tokens, compact_positions: true, nesting: nesting)
  @tokens = lexer.tokenize(tolerant: tolerant)
  preprocess_tokens!
  # Racc consumes the pair immediately, but an override of next_token can retain it.
  @token_pair = [nil, nil] if method(:next_token).owner == Parselly::Parser
  errors = [] if tolerant
  ast = tolerant ? parse_with_recovery(errors) : parse_from_tokens(@tokens)
  ast.freeze_tree if ast && freeze
  tolerant ? Parselly::ParseResult.new(ast, errors) : ast
rescue Parselly::ParseError => e
  raise unless tolerant

  Parselly::ParseResult.new(nil, [e.error])
ensure
  @tokens = @current_position = @completed_selectors = @token_pair = nil
  # Racc keeps the last tree on different stacks in its native and Ruby runtimes.
  @vstack = @tstack = nil if defined?(@vstack)
  @racc_vstack = @racc_tstack = @racc_state = @racc_val = nil if defined?(@racc_vstack)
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
  # The depth check runs after parsing, so a prefix may still contain an oversized tree.
  selectors = @max_depth ? [] : @completed_selectors
  start = selectors.empty? ? 0 : separators[selectors.size - 1] + 1
  separators << @tokens.length - 1
  separators.drop(selectors.length).each do |index|
    segment = @tokens[start, index - start]
    segment << Parselly::Lexer::Token.new(type: false, position: @tokens[index].position)
    start = index + 1
    begin
      selectors << parse_from_tokens(segment, single: true)
    rescue Parselly::ParseError => e
      errors << e.error
    end
  end
  selector_list_node(selectors) unless selectors.empty?
end

def selector_list_node(selectors)
  result = Node.new(:selector_list, nil, selectors.first, selectors.last.source_end_offset)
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

def parse_from_tokens(tokens, single: false)
  original_tokens = @tokens
  @tokens = tokens
  @completed_selectors = []
  @index = @relative ? -1 : 0
  @current_position = nil
  last = do_parse
  ast = single ? last : selector_list_node(@completed_selectors << last)
  validate_max_depth!(ast, single ? 2 : 1) if @max_depth
  ast
ensure
  @tokens = original_tokens
end

def parse_error(message, position)
  position = position.to_h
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

def descendant_node(left, right)
  Node.new(:descendant_combinator, ' ', right, right.source_start_offset,
           source_start_offset: left.source_end_offset)
end

def qualified_name_node(type, prefix, name)
  if prefix.respond_to?(:raw)
    namespace = prefix.value
    raw_prefix = prefix.raw
  else
    namespace = prefix.type == :PIPE ? '' : '*'
    raw_prefix = namespace
  end
  raw_name = name.respond_to?(:raw) ? name.raw : name.value
  Node.new(type, name.value, prefix.position, name.position[:end_offset],
           raw_value: "#{raw_prefix}|#{raw_name}", namespace: namespace)
end

def prefixed_node(type, tokens, name, prefix = nil)
  Node.new(type, name.value, tokens.first.position, tokens.last.position[:end_offset],
           raw_value: name.raw, prefix: prefix)
end

def bare_pseudo_node(tokens, prefix)
  token = tokens.last
  name = pseudo_name(token.value)
  functions = prefix == '::' ? FUNCTION_ONLY_ELEMENTS : FUNCTION_ONLY_CLASSES
  if functions.include?(name)
    spaced = @tokens[@index - 1].type == :DESCENDANT && @tokens[@index]&.type == :LPAREN
    raise_syntax_error("Parse error: expected '(' immediately after '#{prefix}#{token.value}'",
                       spaced ? @current_position : token.position)
  end

  element = prefix == '::' || LEGACY_PSEUDO_ELEMENT_NAMES.include?(name)
  prefixed_node(element ? :pseudo_element : :pseudo_class, tokens, token, prefix)
end

def an_plus_b_node(terms)
  parts = terms.flatten(1)
  parts.compact!
  raw_parts = parts.map(&:raw)
  # A short hex escape can absorb the next token's first digit.
  if raw_parts.length > 1 && raw_parts[-2].match?(/\\[0-9a-f]{1,5}\z/i) && raw_parts.last.match?(/\A\d/)
    raw_parts[-2] += ' '
  end
  Node.new(:an_plus_b, parts.join, parts.first.position, parts.last.position[:end_offset],
           raw_value: raw_parts.join)
end

def argument_node(token)
  quote = token.quote if token.respond_to?(:quote)
  Node.new(:argument, token.value, token.position, raw_value: token.raw, quote: quote)
end

def custom_ident(token, transition_type: false)
  name = token.value.downcase(:ascii)
  if RESERVED_IDENTS.include?(name) || (transition_type && (name == 'none' || name.start_with?('-ua-')))
    raise_syntax_error("Parse error: invalid custom identifier '#{token.value}'", token.position)
  end
  token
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
      if name && tokens[-2]&.type == :COLON
        functions = tokens[-3]&.type == :COLON ? PSEUDO_ELEMENT_FUNCTIONS : PSEUDO_CLASS_FUNCTIONS
        previous.type = functions.fetch(name, :IDENT)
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
            token_gap?(previous, token)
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

def validate_max_depth!(node, level = 1)
  stack = [node, level]

  until stack.empty?
    depth = stack.pop
    current = stack.pop
    if depth > @max_depth
      raise Parselly::ParseError, parse_error(
        "Input exceeds max_depth #{@max_depth}",
        current.position
      )
    end
    current.children.each { |child| stack << child << (depth + 1) }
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
  return [token.type, value] unless @token_pair

  @token_pair[0] = token.type
  @token_pair[1] = value
  @token_pair
end

def on_error(token_id, val, vstack)
  pos = @current_position || { line: '?', column: '?' }
  reason = if token_id.zero?
             end_of_input_error(vstack)
           elsif val.is_a?(Parselly::Lexer::Token) && val.type == :DESCENDANT
             'unexpected whitespace before this token'
           else
             "unexpected #{token_to_str(token_id) || '?'} '#{val&.value}'"
           end
  raise_syntax_error("Parse error: #{reason} at #{pos[:line]}:#{pos[:column]}", pos)
end

def end_of_input_error(stack)
  previous = @tokens[-2]
  return 'expected a selector' unless previous

  case previous.type
  when :LBRACKET
    return 'expected an attribute name'
  when :LPAREN
    return 'expected a function argument'
  when :HASH, :DOT, :COLON
    return "expected an identifier after '#{previous.value}'"
  when :PIPE
    return "expected a name after '|'"
  when :SIGN
    expected = @tokens[-3]&.type == :LPAREN ? 'a number or formula' : 'a number'
    return "expected #{expected} after '#{previous.value}'"
  when :EQUAL, :INCLUDES, :DASHMATCH, :PREFIXMATCH, :SUFFIXMATCH, :SUBSTRINGMATCH
    return "expected an attribute value after '#{previous.value}'"
  when :CHILD, :ADJACENT, :SIBLING, :COLUMN, :OF
    return "expected a selector after '#{previous.value}'"
  end

  stack.reverse_each do |item|
    next unless item.is_a?(Parselly::Lexer::Token)

    if item.type == :LPAREN
      return "expected another argument after ','" if previous.type == :COMMA

      return "expected ')' before end of input"
    end
    return "expected ']' before end of input" if item.type == :LBRACKET
  end
  previous.type == :COMMA ? "expected a selector after ','" : 'unexpected end of input'
end
