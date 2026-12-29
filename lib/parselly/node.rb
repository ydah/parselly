# frozen_string_literal: true

require 'set'
require_relative 'token_position'

module Parselly
  # Represents a node in the Abstract Syntax Tree (AST) for CSS selectors.
  class Node
    include Enumerable

    SIMPLE_SELECTOR_TYPES = Set[
      :type_selector,
      :universal_selector,
      :nesting_selector,
      :id_selector,
      :class_selector,
      :attribute_selector,
      :pseudo_class,
      :pseudo_function,
      :pseudo_element,
      :pseudo_element_function
    ].freeze

    COMBINATOR_TYPES = {
      child_combinator: '>',
      adjacent_combinator: '+',
      sibling_combinator: '~',
      descendant_combinator: ' ',
      column_combinator: '||'
    }.freeze

    class ChildList < Array
      def initialize(owner)
        @owner = owner
        super()
      end

      def <<(node)
        return super if frozen? || !@owner
        return self if node.nil?

        validate_child!(node)
        @owner.__send__(:invalidate_cache)
        super
        attach(node)
        self
      end

      def push(*nodes)
        return self << nodes.first if nodes.size == 1

        replace(self + nodes)
      end
      alias append push

      def replace(nodes)
        return super if frozen? || !@owner

        nodes = [].replace(nodes)
        added = {}.compare_by_identity
        nodes.each { |node| added[node] = true }
        raise ArgumentError, 'duplicate child' if added.size != nodes.size

        removed = reject { |node| added.delete(node) }
        parents = {}.compare_by_identity
        added.each_key do |node|
          validate_child!(node)
          parents[node.parent] = true if node.parent
        end
        raise FrozenError, 'cannot detach a frozen child' if removed.any?(&:frozen?)

        @owner.__send__(:invalidate_cache)
        super(nodes)
        removed.each { |node| node.instance_variable_set(:@parent, nil) }
        parents.each_key do |parent|
          parent.__send__(:child_list).delete_if { |child| added.key?(child) }
        end
        added.each_key { |node| node.instance_variable_set(:@parent, @owner) }
        self
      end

      # Array mutators bypass << and []=. Validate their result before moving any child.
      %i[
        []= concat unshift prepend insert pop shift clear delete delete_at slice!
        delete_if keep_if reject! select! filter! map! collect! fill compact! flatten! uniq!
        reverse! rotate! shuffle! sort! sort_by!
      ].each do |operation|
        define_method(operation) do |*args, **options, &block|
          return super(*args, **options, &block) if frozen? || !@owner

          if options.empty?
            return change_child(last, nil) { super() } if operation == :pop && args.empty?
            return change_child(first, nil) { super() } if operation == :shift && args.empty?
            if operation == :delete_at && args.size == 1 && args.first.is_a?(Integer)
              return change_child(self[args.first], nil) { super(args.first) }
            end
            if args.size == 2 && args.first.is_a?(Integer) && args.last.is_a?(Node)
              index, node = args
              if operation == :[]= && self[index]
                return change_child(self[index], node) { super(index, node) }
              elsif operation == :insert && index.between?(-size - 1, size)
                return change_child(nil, node) { super(index, node) }
              end
            end
          end

          updated = to_a
          result = updated.public_send(operation, *args, **options, &block)
          return enum_for(operation) if args.empty? && result.is_a?(Enumerator)

          replace(updated) unless size == updated.size && each_index.all? { |i| self[i].equal?(updated[i]) }
          result.equal?(updated) ? self : result
        end
      end

      private

      def initialize_copy(other)
        super
        @owner = nil
      end

      def change_child(outgoing, incoming)
        return outgoing if outgoing.equal?(incoming)
        validate_child!(incoming) if incoming
        raise FrozenError, 'cannot detach a frozen child' if outgoing&.frozen?

        @owner.__send__(:invalidate_cache)
        result = yield
        outgoing&.instance_variable_set(:@parent, nil)
        attach(incoming) if incoming
        result
      end

      def attach(node)
        node.parent.remove_child(node) if node.parent
        node.instance_variable_set(:@parent, @owner)
      end

      def validate_child!(node)
        raise ArgumentError, 'child must be a Parselly::Node' unless node.is_a?(Node)

        parent = node.parent
        raise ArgumentError, 'duplicate child' if parent.equal?(@owner)
        if node.frozen? || (parent && (parent.__send__(:child_list).frozen? || node.ancestors.any?(&:frozen?)))
          raise FrozenError, 'cannot move a frozen child'
        end

        ancestor = @owner
        while ancestor
          raise ArgumentError, 'child would create a cycle' if ancestor.equal?(node)

          ancestor = ancestor.parent
        end
      end
    end

    attr_writer :position
    attr_accessor :type, :value, :raw_value, :namespace, :quote, :modifier, :prefix
    attr_reader :children, :parent, :source_start_offset, :source_end_offset

    def initialize(type, value = nil, position = {}, source_end_offset = nil,
                   raw_value: nil, line: nil, column: nil, offset: nil,
                   start_line: nil, start_column: nil, start_offset: nil,
                   end_line: nil, end_column: nil, end_offset: nil, source_start_offset: nil,
                   namespace: nil, quote: nil, modifier: nil, prefix: nil)
      @type = type
      @value = value
      @raw_value = raw_value.nil? ? value : raw_value
      @children = ChildList.new(self)
      @parent = nil
      @namespace = namespace
      @quote = quote
      @modifier = modifier
      @prefix = prefix

      position = position.token_position if position.is_a?(Node)
      if position.is_a?(TokenPosition) && position.frozen? && line.nil? && column.nil? && offset.nil? &&
         start_line.nil? && start_column.nil? && start_offset.nil? &&
         end_line.nil? && end_column.nil? && end_offset.nil?
        @position = position
        @source_start_offset = source_start_offset || position.offset
      else
        @position = case position
                    when TokenPosition then position.to_h
                    when Hash then position.dup
                    when nil then {}
                    else raise ArgumentError, 'position must be a Hash or Node'
                    end
        @position[:line] = line unless line.nil?
        @position[:column] = column unless column.nil?
        @position[:offset] = offset unless offset.nil?
        @position[:start_line] = start_line unless start_line.nil?
        @position[:start_column] = start_column unless start_column.nil?
        @position[:start_offset] = start_offset unless start_offset.nil?
        @position[:end_line] = end_line unless end_line.nil?
        @position[:end_column] = end_column unless end_column.nil?
        @position[:end_offset] = end_offset unless end_offset.nil?
        @source_start_offset = source_start_offset || @position[:start_offset] || @position[:offset]
      end
      @source_end_offset = source_end_offset || @position[:end_offset]
      @descendants_cache = nil
    end

    def position
      return @position unless @position.is_a?(TokenPosition)
      return @position.to_h.freeze if frozen?

      @position = @position.to_h
    end

    def source_range
      @source_start_offset...@source_end_offset if @source_start_offset && @source_end_offset
    end

    def children=(nodes)
      @children.replace(Array(nodes))
    end

    def parent=(node)
      return node if node.equal?(parent)

      if node.nil?
        parent.remove_child(self)
      else
        raise ArgumentError, 'parent must be a Parselly::Node' unless node.is_a?(Node)

        node.add_child(self)
      end
      node
    end

    def add_child(node)
      return nil if node.nil?

      @children << node
      node
    end

    def replace_child(index, new_node)
      return nil if new_node.nil?
      return nil if index.negative? || index >= @children.size

      @children[index] = new_node
    end

    def insert_child(index, node)
      return nil if node.nil?
      return nil if index.negative? || index > @children.size

      @children.insert(index, node)
      node
    end

    def remove_child(node_or_index)
      if node_or_index.is_a?(Integer)
        return nil if node_or_index.negative? || node_or_index >= @children.size

        return @children.delete_at(node_or_index)
      end

      index = child_index(node_or_index)
      @children.delete_at(index) if index
    end

    def insert_before(reference_child, new_child)
      index = child_index(reference_child)
      return nil unless index

      insert_child(index, new_child)
    end

    def insert_after(reference_child, new_child)
      index = child_index(reference_child)
      return nil unless index

      insert_child(index + 1, new_child)
    end

    def ancestors
      result = []
      node = parent
      while node
        result << node
        node = node.parent
      end
      result
    end

    def descendants
      return @descendants_cache if @descendants_cache

      nodes = [*children]
      nodes.each { |node| nodes.concat(node.children) unless node.children.empty? }
      nodes.freeze
      @descendants_cache = nodes unless frozen?
      nodes
    end

    def each
      return enum_for(:each) unless block_given?

      stack = [self]
      until stack.empty?
        node = stack.pop
        yield node
        node.children.reverse_each { |child| stack << child }
      end

      self
    end

    NO_TYPE_FILTER = Object.new.freeze
    private_constant :NO_TYPE_FILTER

    def find_all(type = NO_TYPE_FILTER)
      return super() if type.equal?(NO_TYPE_FILTER)

      select { |node| node.type == type }
    end

    def siblings
      return [] unless parent

      parent.children.reject { |child| child.equal?(self) }
    end

    def to_tree(indent = 0)
      lines = []
      stack = [[self, indent]]
      until stack.empty?
        node, depth = stack.pop
        line = '  ' * depth << node.type.to_s
        line << "(#{node.value.inspect})" if node.value
        line << " [#{node.position[:line]}:#{node.position[:column]}]" unless node.position.empty?
        lines << line
        node.children.reverse_each { |child| stack << [child, depth + 1] }
      end
      lines.join("\n")
    end

    def inspect
      "#<#{self.class.name} type=#{type} value=#{value.inspect} children=#{children.size}>"
    end

    def to_selector(mode: :normalized)
      validate_selector_mode!(mode)

      output = +''
      preserve = mode == :preserve
      previous = nil
      stack = [self]
      until stack.empty?
        node = stack.pop
        if node.is_a?(String)
          terminate_hex_escape(output, previous) if preserve && node.start_with?(' ')
          output << node
          next
        end

        case node.type
        when :selector_list
          push_joined_children(stack, node.children)
        when :selector
          leading = COMBINATOR_TYPES[node.children.first&.type]
          if leading
            output << leading << ' ' unless leading == ' '
            node.children.drop(1).reverse_each { |child| stack << child }
          else
            node.children.reverse_each { |child| stack << child }
          end
        when :type_selector, :universal_selector, :attribute
          output << selector_name_for(node, mode)
        when :id_selector
          output << '#' << selector_identifier(node, mode)
        when :class_selector
          output << '.' << selector_identifier(node, mode)
        when :attribute_selector
          append_attribute(output, node, mode)
        when :pseudo_class, :pseudo_element, :pseudo_function, :pseudo_element_function
          prefix = node.type == :pseudo_element || node.type == :pseudo_element_function ? '::' : ':'
          prefix = node.prefix if preserve && node.prefix
          output << prefix << selector_identifier(node, mode)
          if node.type == :pseudo_function || node.type == :pseudo_element_function
            output << '('
            stack << ')'
            if node.children.size == 1
              stack << node.children.first
            elsif node.type == :pseudo_element_function && node.children.last&.prefix == '.'
              node.children.reverse_each { |child| stack << child }
            else
              part = node.type == :pseudo_element_function && node.value.to_s.casecmp?('part')
              push_joined_children(stack, node.children, part ? ' ' : ', ')
            end
          end
        when :descendant_combinator, :child_combinator, :adjacent_combinator, :sibling_combinator, :column_combinator
          terminate_hex_escape(output, previous) if preserve
          output << ' '
          output << COMBINATOR_TYPES.fetch(node.type) << ' ' unless node.type == :descendant_combinator
        when :nth_selector_argument
          push_joined_children(stack, node.children, ' of ')
        when :argument
          output << '.' if node.prefix == '.'
          if node.quote
            append_string(output, node, mode, node.quote)
          else
            output << selector_identifier(node, mode)
          end
        when :integer_argument, :an_plus_b
          output << (preserve && node.raw_value ? node.raw_value : node.value).to_s
        when :nesting_selector, :wildcard_argument, :value,
             :equal_operator, :includes_operator, :dashmatch_operator,
             :prefixmatch_operator, :suffixmatch_operator, :substringmatch_operator
          output << node.value.to_s
        else
          node.children.reverse_each { |child| stack << child }
        end
        previous = node
      end
      output
    end

    def id?
      any? { |node| node.type == :id_selector }
    end

    def id
      each { |node| return node.value if node.type == :id_selector }
      nil
    end

    def ids
      collect_nodes(:id_selector, &:value)
    end

    def classes
      collect_nodes(:class_selector, &:value)
    end

    def attribute?
      any? { |node| node.type == :attribute_selector }
    end

    def attributes
      collect_nodes(:attribute_selector) { |node| extract_attribute_info(node) }
    end

    def attribute_selectors
      collect_nodes(:attribute_selector) { |node| extract_attribute_node(node) }
    end

    def pseudo_classes
      names = []
      each do |node|
        case node.type
        when :pseudo_class, :pseudo_element, :pseudo_function, :pseudo_element_function
          names << node.value
        end
      end
      names
    end

    def pseudo_class_names
      collect_nodes(:pseudo_class, &:value)
    end

    def pseudo_element_names
      names = []
      each do |node|
        names << node.value if node.type == :pseudo_element || node.type == :pseudo_element_function
      end
      names
    end

    def pseudo_function_names
      collect_nodes(:pseudo_function, &:value)
    end

    def type_selector?
      any? { |node| node.type == :type_selector }
    end

    def type_names
      collect_nodes(:type_selector, &:value)
    end

    def type_selectors
      collect_nodes(:type_selector) do |node|
        detail = { name: node.value, raw_name: node.raw_value, position: node.position }
        detail[:namespace] = node.namespace unless node.namespace.nil?
        detail
      end
    end

    def combinators
      result = []
      each do |node|
        next unless COMBINATOR_TYPES.key?(node.type)

        result << { type: node.type, value: node.value, position: node.position }
      end
      result
    end

    def selector_list?
      type == :selector_list
    end

    def complex_selector?
      type == :selector || any? { |node| COMBINATOR_TYPES.key?(node.type) }
    end

    def compound_selector?
      case type
      when :selector_list
        children.size == 1 && children.first.compound_selector?
      when :simple_selector_sequence
        children.count { |child| SIMPLE_SELECTOR_TYPES.include?(child.type) } > 1
      else
        false
      end
    end

    def specificities(parent_specificity: nil)
      if parent_specificity.nil?
        return selector_list? ? children.map(&:specificity) : [specificity]
      end

      unless parent_specificity.is_a?(Array) && parent_specificity.size == 3 &&
             parent_specificity.all? { |count| count.is_a?(Integer) && count >= 0 }
        raise ArgumentError, 'parent_specificity must be an array of three non-negative integers'
      end

      selectors = selector_list? ? children : [self]
      selectors.map { |selector| selector_specificity(selector, parent_specificity) }
    end

    def specificity(parent_specificity: nil)
      return selector_specificity(self, nil) if parent_specificity.nil?

      specificities(parent_specificity: parent_specificity).max || [0, 0, 0]
    end

    private def selector_specificity(selector, parent_score)
      score = parent_score && implicit_parent?(selector) ? parent_score.dup : [0, 0, 0]
      stack = [selector]
      until stack.empty?
        node = stack.pop
        if node.is_a?(SelectorScores)
          score = node.advance(score, stack)
          next
        end

        case node.type
        when :selector_list
          if node.children.size > 1
            list = SelectorScores.new(score, [*node.children], [0, 0, 0])
            stack << list << list.remaining.pop
            score = [0, 0, 0]
          else
            stack.concat(node.children)
          end
        when :selector, :simple_selector_sequence, :nth_selector_argument
          stack.concat(node.children)
        when :nesting_selector
          next unless parent_score

          3.times { |index| score[index] += parent_score[index] }
        when :id_selector
          score[0] += 1
        when :class_selector, :attribute_selector, :pseudo_class
          score[1] += 1
        when :type_selector, :pseudo_element
          score[2] += 1
        when :pseudo_element_function
          next if node.children.size == 1 && node.children.first.type == :wildcard_argument

          score[2] += 1
          stack.concat(node.children) if node.value.to_s.casecmp?('slotted')
        when :pseudo_function
          case node.value.to_s.downcase
          when 'where'
            next
          when 'is', 'not', 'has'
            stack.concat(node.children)
          when 'host', 'host-context', 'nth-child', 'nth-last-child'
            score[1] += 1
            stack.concat(node.children)
          else
            score[1] += 1
          end
        end
      end
      score
    end

    def to_h
      map_tree { |node, children| node_hash(node, children) }
    end

    def as_json(*)
      to_h
    end

    def deconstruct_keys(keys)
      return to_h if keys.nil?

      hash = keys.include?(:children) ? to_h : node_hash(self, nil)
      hash.slice(*keys)
    end

    def freeze_tree
      each do |node|
        node.value.freeze
        node.raw_value.freeze
        node.position.freeze
        node.namespace.freeze
        node.quote.freeze
        node.modifier.freeze
        node.prefix.freeze
        node.child_list.freeze
        node.freeze
      end
    end

    def dup_tree
      map_tree do |node, children|
        duplicate = node.class.new(
          node.type,
          node.value.dup,
          node.instance_of?(Node) ? node.token_position : node.position,
          raw_value: node.raw_value.dup,
          namespace: node.namespace.dup,
          quote: node.quote.dup,
          modifier: node.modifier.dup,
          prefix: node.prefix.dup
        )
        duplicate.copy_source_range(node)
        children.each { |child| duplicate.add_child(child) }
        duplicate
      end
    end
    alias deep_dup dup_tree

    protected

    def child_list
      @children
    end

    def token_position
      @position
    end

    def copy_source_range(node)
      @source_start_offset = node.source_start_offset
      @source_end_offset = node.source_end_offset
    end

    private

    def child_index(node)
      @children.index { |child| child.equal?(node) }
    end

    def initialize_copy(other)
      super
      @parent = nil
      @descendants_cache = nil
      @position = other.position.dup
      @children = ChildList.new(self)
      other.children.each { |child| add_child(child.dup_tree) }
    end

    def implicit_parent?(selector)
      return true if selector.type == :selector && COMBINATOR_TYPES.key?(selector.children.first&.type)

      selector.none? { |node| node.type == :nesting_selector }
    end

    def push_joined_children(stack, children, separator = ', ')
      index = children.length
      while index.positive?
        index -= 1
        stack << children[index]
        stack << separator if index.positive?
      end
    end

    def node_hash(node, children)
      {
        type: node.type,
        value: node.value,
        raw_value: node.raw_value,
        namespace: node.namespace,
        quote: node.quote,
        modifier: node.modifier,
        prefix: node.prefix,
        position: node.position&.empty? ? nil : node.position,
        children: children
      }.compact
    end

    def map_tree
      results = []
      each.to_a.reverse_each do |node|
        children = node.children.map { results.pop }
        results << yield(node, children)
      end
      results.first
    end

    def invalidate_cache
      @descendants_cache = nil
      node = parent
      while node
        node.instance_variable_set(:@descendants_cache, nil)
        node = node.parent
      end
    end

    def collect_nodes(type)
      result = []
      each { |node| result << yield(node) if node.type == type }
      result
    end

    def extract_attribute_info(node)
      info = {}

      if node.value
        info[:name] = node.value
        return info
      end

      node.children.each do |child|
        case child.type
        when :attribute
          info[:name] = child.value
        when :equal_operator, :includes_operator, :dashmatch_operator,
             :prefixmatch_operator, :suffixmatch_operator, :substringmatch_operator
          info[:operator] = child.value
        when :value
          info[:value] = child.value
        end
      end

      info[:modifier] = node.modifier if node.modifier
      info
    end

    def extract_attribute_node(node)
      info = {}

      if node.value
        info[:name] = node.value
        info[:raw_name] = node.raw_value
        info[:namespace] = node.namespace unless node.namespace.nil?
        info[:position] = node.position unless node.position.empty?
        return info
      end

      info[:modifier] = node.modifier if node.modifier
      node.children.each do |child|
        case child.type
        when :attribute
          info[:name] = child.value
          info[:raw_name] = child.raw_value
          info[:namespace] = child.namespace unless child.namespace.nil?
          info[:position] = child.position unless child.position.empty?
        when :equal_operator, :includes_operator, :dashmatch_operator,
             :prefixmatch_operator, :suffixmatch_operator, :substringmatch_operator
          info[:operator] = child.value
        when :value
          info[:value] = child.value
          info[:raw_value] = child.raw_value
          info[:quote] = child.quote if child.quote
        end
      end

      info
    end

    def append_attribute(output, node, mode)
      if node.value
        output << '[' << selector_name_for(node, mode) << ']'
        return
      end

      attr_name = nil
      operator = nil
      attr_value = nil

      node.children.each do |child|
        case child.type
        when :attribute
          attr_name = selector_name_for(child, mode)
        when :equal_operator, :includes_operator, :dashmatch_operator,
             :prefixmatch_operator, :suffixmatch_operator, :substringmatch_operator
          operator = child.value
        when :value
          attr_value = child
        end
      end

      output << '[' << attr_name.to_s
      if operator && attr_value
        output << operator.to_s
        append_string(output, attr_value, mode, '"')
        if node.modifier
          terminate_hex_escape(output, attr_value) if mode == :preserve
          output << ' ' << node.modifier.to_s
        end
      end
      output << ']'
    end

    def terminate_hex_escape(output, node)
      raw = node&.raw_value.to_s
      return unless raw.include?('\\') && output.end_with?(raw)

      output << ' ' if /(?<!\\)(?:\\\\)*\\[0-9a-fA-F]{1,6}\z/.match?(raw)
    end

    def selector_name_for(node, mode)
      return node.raw_value.to_s if mode == :preserve && node.raw_value

      local = node.type == :universal_selector ? '*' : selector_identifier(node, mode)
      return local if node.namespace.nil?

      wildcard = node.namespace == '*' && !node.raw_value.to_s.match?(/\A\\(?:\*|0{0,4}2a\s?)\|/i)
      prefix = wildcard ? '*' : Parselly.sanitize(node.namespace.to_s)
      "#{prefix}|#{local}"
    end

    def selector_identifier(node, mode)
      return node.raw_value.to_s if mode == :preserve && node.raw_value

      value = node.value.to_s
      SIMPLE_IDENTIFIER.match?(value) ? value : Parselly.sanitize(value)
    end

    def append_string(output, node, mode, delimiter)
      delimiter = node.quote.to_s if mode == :preserve
      text = mode == :preserve ? node.raw_value.to_s : escape_string(node.value.to_s, delimiter)
      output << delimiter << text << delimiter
    end

    def escape_string(string, delimiter)
      escapes = delimiter == '"' ? /[\x00-\x1f\x7f"\\]/ : /[\x00-\x1f\x7f'\\]/
      return string unless escapes.match?(string)

      string.gsub(escapes) do |char|
        case char
        when delimiter, '\\' then "\\#{char}"
        when "\0" then "\uFFFD"
        else Parselly.escaped_hex(char)
        end
      end
    end

    def validate_selector_mode!(mode)
      return if [:normalized, :preserve].include?(mode)

      raise ArgumentError, "unknown selector serialization mode: #{mode.inspect}"
    end

    SelectorScores = Struct.new(:parent_score, :remaining, :best) do
      def advance(score, stack)
        best.replace(score) if (score <=> best).positive?
        if remaining.empty?
          parent_score[0] += best[0]
          parent_score[1] += best[1]
          parent_score[2] += best[2]
          parent_score
        else
          stack << self << remaining.pop
          score.fill(0)
        end
      end
    end
    private_constant :SelectorScores
  end
end
