# frozen_string_literal: true

require_relative '../lib/parselly'

parser = Parselly::Parser.new

selectors = {
  simple: 'div#main.content[data-state="ready"]:hover',
  list: (1..100).map { |index| ".item-#{index}[data-index=\"#{index}\"]" }.join(', '),
  deep: "#{'section > ' * 100}article.card:nth-child(2n+1 of .featured)",
  nested: "#{':is(' * 100}#main#{')' * 100}",
  crlf: (1..100).map { |index| ".項目#{index}" }.join(",\r\n"),
  classes: ".#{(1..200).map { |index| "class-#{index}" }.join('.')}"
}.freeze

iterations = Integer(ENV.fetch('ITERATIONS', '1_000'))
abort 'ITERATIONS must be positive' unless iterations.positive?

def measure(label, iterations)
  yield
  before = GC.stat(:total_allocated_objects)
  start = Process.clock_gettime(Process::CLOCK_MONOTONIC)
  iterations.times { yield }
  elapsed = Process.clock_gettime(Process::CLOCK_MONOTONIC) - start
  allocated = GC.stat(:total_allocated_objects) - before
  rate = elapsed.positive? ? format('%.2f', iterations / elapsed) : 'n/a'
  puts format('%-28s %10.6f %12s %12.1f', label, elapsed, rate, allocated.fdiv(iterations))
end

puts RUBY_DESCRIPTION
puts "Iterations: #{iterations}"
puts format('%-28s %10s %12s %12s', 'case', 'seconds', 'ops/sec', 'objects/op')

selectors.each do |name, selector|
  measure("#{name} tokenize", iterations) do
    Parselly::Lexer.new(selector).tokenize
  end

  measure("#{name} parse", iterations) do
    parser.parse(selector)
  end

  ast = parser.parse(selector)
  raise "Round trip failed for #{name}" unless ast.to_selector == selector.gsub("\r\n", ' ')

  measure("#{name} to_selector", iterations) do
    ast.to_selector
  end

  measure("#{name} specificity", iterations) do
    ast.specificity
  end

  measure("#{name} traverse", iterations) do
    ast.count
  end

  measure("#{name} extract classes", iterations) do
    ast.classes
  end

  measure("#{name} extract attributes", iterations) do
    ast.attributes
  end

  measure("#{name} descendants (cached)", iterations) do
    ast.descendants
  end
end

rules = parser.parse('&:hover, > img, :where(&) .title', nesting: true)
parent_score = parser.parse('article, #main').specificity
raise 'Incorrect nesting score' unless rules.specificity(parent_specificity: parent_score) == [1, 1, 0]
measure('nesting specificity', iterations) do
  rules.specificity(parent_specificity: parent_score)
end

invalid = 'a, div >, [x=], :is(.card, #main)'
result = parser.parse(invalid, tolerant: true)
raise 'Incorrect recovery' unless result.errors.size == 2 && result.ast.to_selector == 'a, :is(.card, #main)'
measure('tolerant recovery', iterations) do
  parser.parse(invalid, tolerant: true)
end

late_error = "#{selectors.fetch(:list)}, [x=]"
recovered = parser.parse(late_error, tolerant: true)
raise 'Incorrect list recovery' unless recovered.errors.size == 1 && recovered.ast.to_selector == selectors.fetch(:list)
measure('late list error', iterations) do
  parser.parse(late_error, tolerant: true)
end
measure('list deep_dup', iterations) do
  recovered.ast.deep_dup
end

long_input = '.card' * 2_500
limited = parser.parse(long_input, max_tokens: 4, tolerant: true)
raise 'Incorrect token limit' unless limited.empty? && limited.first_error[:offset] == 10
measure('early token limit', iterations) do
  parser.parse(long_input, max_tokens: 4, tolerant: true)
end

sequence = parser.parse(selectors.fetch(:classes)).children.first
measure('remove and reattach', iterations) do
  sequence.add_child(sequence.children.pop)
end
raise 'Incorrect class order after editing' unless sequence.to_selector == selectors.fetch(:classes)
