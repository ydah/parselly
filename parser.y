class Parselly::Parser
  expect 0
  error_on_expect_mismatch
  token IDENT STRING BAD_STRING NUMBER OF
        HASH DOT STAR
        LBRACKET RBRACKET
        LPAREN RPAREN
        COLON COMMA
        CHILD ADJACENT SIBLING DESCENDANT COLUMN
        EQUAL INCLUDES DASHMATCH
        PREFIXMATCH SUFFIXMATCH SUBSTRINGMATCH
        MINUS PIPE SIGN NTH_IDENT NTH_OFFSET

rule
  selector_list
    : complex_selector (COMMA complex_selector)*
      {
        result = Node.new(:selector_list, nil, val[0].position)
        result.add_child(val[0])
        val[1].each { |pair| result.add_child(pair[1]) }
      }
    ;

  complex_selector
    : compound_selector (combinator compound_selector)*
      {
        if val[1].empty?
          result = val[0]
        else
          result = val[0]
          val[1].each do |pair|
            node = Node.new(:selector, nil, result.position)
            node.add_child(result)
            node.add_child(pair[0])
            node.add_child(pair[1])
            result = node
          end
        end
      }
    ;

  combinator
    : CHILD
      { result = Node.new(:child_combinator, '>', token_position(val[0])) }
    | ADJACENT
      { result = Node.new(:adjacent_combinator, '+', token_position(val[0])) }
    | SIBLING
      { result = Node.new(:sibling_combinator, '~', token_position(val[0])) }
    | DESCENDANT
      { result = Node.new(:descendant_combinator, ' ', token_position(val[0])) }
    | COLUMN
      { result = Node.new(:column_combinator, '||', token_position(val[0])) }
    ;

  compound_selector
    : simple_selector_head simple_selector_tail
      {
        result = Node.new(:simple_selector_sequence, nil, val[0].position)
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
      { result = Node.new(:type_selector, token_value(val[0]), token_position(val[0]), raw_value: token_raw(val[0])) }
    | STAR
      { result = Node.new(:universal_selector, '*', token_position(val[0])) }
    | IDENT PIPE IDENT
      {
        result = Node.new(
          :type_selector,
          token_value(val[2]),
          token_position(val[0]),
          raw_value: "#{token_raw(val[0])}|#{token_raw(val[2])}",
          namespace: token_value(val[0])
        )
      }
    | STAR PIPE IDENT
      {
        result = Node.new(
          :type_selector,
          token_value(val[2]),
          token_position(val[0]),
          raw_value: "*|#{token_raw(val[2])}",
          namespace: '*'
        )
      }
    | PIPE IDENT
      {
        result = Node.new(
          :type_selector,
          token_value(val[1]),
          token_position(val[0]),
          raw_value: "|#{token_raw(val[1])}",
          namespace: ''
        )
      }
    | IDENT PIPE STAR
      {
        result = Node.new(
          :universal_selector,
          '*',
          token_position(val[0]),
          raw_value: "#{token_raw(val[0])}|*",
          namespace: token_value(val[0])
        )
      }
    | STAR PIPE STAR
      {
        result = Node.new(
          :universal_selector,
          '*',
          token_position(val[0]),
          raw_value: '*|*',
          namespace: '*'
        )
      }
    | PIPE STAR
      {
        result = Node.new(
          :universal_selector,
          '*',
          token_position(val[0]),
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
      { result = Node.new(:id_selector, token_value(val[1]), token_position(val[0]), raw_value: token_raw(val[1])) }
    ;

  class_selector
    : DOT IDENT
      { result = Node.new(:class_selector, token_value(val[1]), token_position(val[0]), raw_value: token_raw(val[1])) }
    ;

  attribute_selector
    : LBRACKET attribute_name RBRACKET
      {
        result = Node.new(
          :attribute_selector,
          val[1].value,
          token_position(val[0]),
          raw_value: val[1].raw_value,
          namespace: val[1].namespace
        )
      }
    | LBRACKET attribute_name attr_matcher attribute_value attr_modifier RBRACKET
      {
        result = Node.new(:attribute_selector, nil, token_position(val[0]), modifier: val[4])
        result.add_child(val[1])
        result.add_child(val[2])
        result.add_child(val[3])
      }
    ;

  attribute_name
    : IDENT
      {
        result = Node.new(:attribute, token_value(val[0]), token_position(val[0]), raw_value: token_raw(val[0]))
      }
    | IDENT PIPE IDENT
      {
        result = Node.new(
          :attribute,
          token_value(val[2]),
          token_position(val[0]),
          raw_value: "#{token_raw(val[0])}|#{token_raw(val[2])}",
          namespace: token_value(val[0])
        )
      }
    | STAR PIPE IDENT
      {
        result = Node.new(
          :attribute,
          token_value(val[2]),
          token_position(val[0]),
          raw_value: "*|#{token_raw(val[2])}",
          namespace: '*'
        )
      }
    | PIPE IDENT
      {
        result = Node.new(
          :attribute,
          token_value(val[1]),
          token_position(val[0]),
          raw_value: "|#{token_raw(val[1])}",
          namespace: ''
        )
      }
    ;

  attr_matcher
    : EQUAL
      { result = Node.new(:equal_operator, '=', token_position(val[0])) }
    | INCLUDES
      { result = Node.new(:includes_operator, '~=', token_position(val[0])) }
    | DASHMATCH
      { result = Node.new(:dashmatch_operator, '|=', token_position(val[0])) }
    | PREFIXMATCH
      { result = Node.new(:prefixmatch_operator, '^=', token_position(val[0])) }
    | SUFFIXMATCH
      { result = Node.new(:suffixmatch_operator, '$=', token_position(val[0])) }
    | SUBSTRINGMATCH
      { result = Node.new(:substringmatch_operator, '*=', token_position(val[0])) }
    ;

  attribute_value
    : STRING
      { result = Node.new(:value, token_value(val[0]), token_position(val[0]), raw_value: token_raw(val[0]), quote: token_quote(val[0])) }
    | IDENT
      { result = Node.new(:value, token_value(val[0]), token_position(val[0]), raw_value: token_raw(val[0])) }
    | NUMBER
      { result = Node.new(:value, token_value(val[0]), token_position(val[0]), raw_value: token_raw(val[0])) }
    ;

  attr_modifier
    :
      { result = nil }
    | IDENT
      { result = attribute_modifier_value(val[0]) }
    ;

  pseudo_class_selector
    : COLON IDENT
      {
        name = token_value(val[1])
        node_type = LEGACY_PSEUDO_ELEMENT_NAMES.include?(pseudo_name(name)) ? :pseudo_element : :pseudo_class
        result = Node.new(node_type, name, token_position(val[0]), raw_value: token_raw(val[1]), prefix: ':')
      }
    | COLON IDENT LPAREN any_value RPAREN
      {
        fn = Node.new(:pseudo_function, token_value(val[1]), token_position(val[0]), raw_value: token_raw(val[1]), prefix: ':')
        fn.add_child(val[3])
        result = fn
      }
    ;

  pseudo_element_selector
    : COLON COLON IDENT
      { result = Node.new(:pseudo_element, token_value(val[2]), token_position(val[0]), raw_value: token_raw(val[2]), prefix: '::') }
    | COLON COLON IDENT LPAREN any_value RPAREN
      {
        fn = Node.new(:pseudo_element_function, token_value(val[2]), token_position(val[0]), raw_value: token_raw(val[2]), prefix: '::')
        fn.add_child(val[4])
        result = fn
      }
    ;

  any_value
    : nth_of_value
      { result = val[0] }
    | STRING
      { result = Node.new(:argument, token_value(val[0]), token_position(val[0]), raw_value: token_raw(val[0]), quote: token_quote(val[0])) }
    | an_plus_b
      { result = val[0] }
    | relative_selector_list
      { result = val[0] }
    ;

  nth_of_value
    : an_plus_b OF selector_list
      {
        result = Node.new(:nth_selector_argument, nil, val[0].position)
        result.add_child(val[0])
        result.add_child(val[2])
      }
    ;

  an_plus_b
    : nth_integer
      { result = Node.new(:an_plus_b, val[0].join, token_position(val[0].first)) }
    | nth_integer IDENT nth_offset?
      { result = Node.new(:an_plus_b, val.join, token_position(val[0].first)) }
    | NTH_IDENT nth_offset?
      { result = Node.new(:an_plus_b, val.join, token_position(val[0])) }
    | SIGN IDENT nth_offset?
      { result = Node.new(:an_plus_b, val.join, token_position(val[0])) }
    | IDENT nth_offset
      { result = Node.new(:an_plus_b, val.join, token_position(val[0])) }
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
      {
        result = Node.new(:selector_list, nil, val[0].position)
        result.add_child(val[0])
        val[1].each { |pair| result.add_child(pair[1]) }
      }
    ;

  relative_selector
    : complex_selector
      { result = val[0] }
    | combinator complex_selector
      {
        result = Node.new(:selector, nil, val[0].position)
        result.add_child(val[0])
        result.add_child(val[1])
      }
    ;

end

---- header
require 'set'

# Pre-computed sets for faster lookup
CAN_END_COMPOUND = Set[:IDENT, :STAR, :RPAREN, :RBRACKET, :NUMBER].freeze
CAN_START_COMPOUND = Set[:IDENT, :STAR, :DOT, :HASH, :LBRACKET, :COLON].freeze
NTH_PSEUDO_NAMES = Set['nth-child', 'nth-last-child', 'nth-of-type', 'nth-last-of-type', 'nth-col', 'nth-last-col'].freeze
AN_PLUS_B_REGEX = /\A(?:even|odd|[+-]?(?:\d*n(?:[+-]\d+)?|\d+))\z/i.freeze
SELECTOR_LIST_PSEUDO_NAMES = Set['is', 'where', 'not'].freeze
RELATIVE_SELECTOR_LIST_PSEUDO_NAMES = Set['has'].freeze
LEGACY_PSEUDO_ELEMENT_NAMES = Set['before', 'after', 'first-line', 'first-letter'].freeze
ATTRIBUTE_MODIFIERS = Set['i', 's'].freeze

---- inner
def parse(input, tolerant: false, max_length: nil, max_tokens: nil, max_depth: nil, freeze: false)
  @errors = []
  @max_depth = max_depth
  @freeze_tree = freeze

  unless input.is_a?(String)
    error = parse_error('Input must be a String', { line: 1, column: 1, offset: 0 })
    return Parselly::ParseResult.new(nil, [error]) if tolerant

    raise Parselly::ParseError, error
  end

  if max_length && input.length > max_length
    error = parse_error("Input exceeds max_length #{max_length}", { line: 1, column: 1, offset: 0 })
    return Parselly::ParseResult.new(nil, [error]) if tolerant

    raise Parselly::ParseError, error
  end

  begin
    @tokens = Parselly::Lexer.new(input, max_tokens: max_tokens).tokenize
  rescue Parselly::ParseError, RuntimeError => e
    if tolerant
      @errors << parse_error_from_exception(e)
      return Parselly::ParseResult.new(nil, @errors)
    end
    raise
  end

  preprocess_tokens!
  @index = 0
  @current_position = { line: 1, column: 1, offset: 0 }

  if tolerant
    ast = parse_with_recovery
    ast = validate_or_recover_tolerant_ast(ast) if ast
    ast.freeze_tree if ast && @freeze_tree
    return Parselly::ParseResult.new(ast, @errors)
  end

  ast = do_parse
  finalize_ast(ast)
  ast.freeze_tree if @freeze_tree
  ast
end

def parse_with_recovery
  do_parse
rescue Parselly::ParseError, RuntimeError => e
  @errors << parse_error_from_exception(e)
  limit = @index - 1
  parse_selector_list_recovery || parse_partial_ast(limit)
end

def validate_or_recover_tolerant_ast(ast)
  finalize_ast(ast)
  ast
rescue Parselly::ParseError => e
  @errors << parse_error_from_exception(e)
  parse_selector_list_recovery(validate: true) || ast
end

def parse_selector_list_recovery(validate: false)
  segments = [[]]
  depth = 0
  @tokens.each do |token|
    case token.first
    when :LPAREN
      depth += 1
    when :RPAREN
      depth -= 1 if depth.positive?
    when :COMMA
      if depth.zero?
        segments << []
        next
      end
    when false
      break
    end
    segments.last << token
  end
  return if segments.size == 1

  result = Node.new(:selector_list, nil, @tokens.first[2])

  segments.each do |segment|
    next if segment.empty?

    begin
      parsed = parse_from_tokens(segment << @tokens.last)
      finalize_ast(parsed) if validate
      result.add_child(parsed.children.first)
    rescue Parselly::ParseError, RuntimeError
      next
    end
  end

  result unless result.children.empty?
end

def parse_partial_ast(limit)
  while limit > 0
    begin
      return parse_from_tokens(@tokens.first(limit) << @tokens.last)
    rescue Parselly::ParseError, RuntimeError
      limit -= 1
    end
  end
  nil
end

def parse_from_tokens(tokens)
  original_tokens = @tokens
  @tokens = tokens
  @index = 0
  @current_position = { line: 1, column: 1, offset: 0 }
  do_parse
ensure
  @tokens = original_tokens
end

def parse_error_from_exception(error)
  return error.error if error.respond_to?(:error)

  line = nil
  column = nil
  offset = nil
  if error.message =~ /at (\d+):(\d+)/
    line = Regexp.last_match(1).to_i
    column = Regexp.last_match(2).to_i
  end
  if error.message =~ /offset (\d+)/
    offset = Regexp.last_match(1).to_i
  end
  { message: error.message, line: line, column: column, offset: offset }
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

def token_value(token)
  token.respond_to?(:value) ? token.value : token
end

def token_raw(token)
  token.respond_to?(:raw) ? token.raw : token_value(token)
end

def token_position(token)
  token.respond_to?(:position) && token.position ? token.position : @current_position
end

def token_quote(token)
  token.respond_to?(:quote) ? token.quote : nil
end

def pseudo_name(name)
  name.to_s.downcase
end

def attribute_modifier_value(token)
  modifier = token_value(token).to_s
  normalized_modifier = modifier.downcase
  return normalized_modifier if ATTRIBUTE_MODIFIERS.include?(normalized_modifier)

  raise_syntax_error("Parse error: invalid attribute modifier '#{modifier}'", token_position(token))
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
      if nth_name && previous.type == :LPAREN
        token.type = :NTH_IDENT
      elsif nth_name && token.value.to_s.casecmp?('of') && %w[nth-child nth-last-child].include?(nth_name) &&
            token_gap?(previous, token) && token_gap?(token, @tokens[index + 1])
        token.type = :OF
        nth_name = nil
      end
    end

    if previous && CAN_END_COMPOUND.include?(previous.type) &&
       CAN_START_COMPOUND.include?(token.type) && token_gap?(previous, token)
      tokens << [:DESCENDANT, ' ', token.position]
    end
    tokens << token
    previous = token
  end
  @tokens = tokens
end

def token_gap?(current, next_tok)
  next_tok.position[:offset] > current.position[:end_offset]
end

def finalize_ast(node)
  validate_known_pseudo_functions!(node)
  validate_max_depth!(node) if @max_depth
end

def validate_known_pseudo_functions!(node)
  return unless node.respond_to?(:children) && node.children

  if node.type == :pseudo_function
    name = pseudo_name(node.value)
    validate_nth_pseudo!(node) if NTH_PSEUDO_NAMES.include?(name)
    validate_selector_list_pseudo!(node) if SELECTOR_LIST_PSEUDO_NAMES.include?(name)
    validate_relative_selector_list_pseudo!(node) if RELATIVE_SELECTOR_LIST_PSEUDO_NAMES.include?(name)
  end

  node.children.compact.each { |child| validate_known_pseudo_functions!(child) }
end

def validate_nth_pseudo!(node)
  child = node.children.first
  index = child&.type == :nth_selector_argument ? child.children.first : child
  return if index&.type == :an_plus_b && AN_PLUS_B_REGEX.match?(index.value)

  raise Parselly::SyntaxError, parse_error(
    "Parse error: invalid argument for :#{node.value}()",
    child&.position || node.position
  )
end

def validate_selector_list_pseudo!(node)
  child = node.children.first
  return if child&.type == :selector_list && !relative_selector_list?(child)

  raise Parselly::SyntaxError, parse_error(
    "Parse error: invalid argument for :#{node.value}()",
    child&.position || node.position
  )
end

def validate_relative_selector_list_pseudo!(node)
  child = node.children.first
  return if child&.type == :selector_list

  raise Parselly::SyntaxError, parse_error(
    "Parse error: invalid argument for :#{node.value}()",
    child&.position || node.position
  )
end

def relative_selector_list?(node)
  node.type == :selector_list &&
    node.children.any? { |child| relative_selector?(child) }
end

def relative_selector?(node)
  node.type == :selector && node.children.first &&
    node.children.first.type.to_s.end_with?('_combinator')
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
  return [false, nil] if @index >= @tokens.size

  token_type, token_value, token_position = @tokens[@index]
  @index += 1
  @current_position = token_position

  [token_type, parser_token_value(token_value, token_position)]
end

def parser_token_value(value, position)
  if value.respond_to?(:position)
    value.position ||= position if value.respond_to?(:position=)
    return value
  end

  Parselly::Lexer::TokenValue.new(value: value, raw: value, position: position)
end

def on_error(token_id, val, vstack)
  token_name = token_to_str(token_id) || '?'
  pos = @current_position || { line: '?', column: '?' }
  raise_syntax_error("Parse error: unexpected #{token_name} '#{token_value(val)}' at #{pos[:line]}:#{pos[:column]}", pos)
end
