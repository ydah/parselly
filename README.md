<h1 align="center">
  <a href="https://ydah.github.io/parselly/"><img src="docs/gem.svg" width="80" alt=""></a><br>
  parselly
</h1>

<p align="center">
  <a href="https://rubygems.org/gems/parselly"><img src="https://img.shields.io/gem/v/parselly?style=flat-square&amp;label=gem&amp;color=319e8c&amp;logo=rubygems&amp;logoColor=white" alt="RubyGems version"></a>
  <a href="parselly.gemspec"><img src="https://img.shields.io/badge/Ruby-2.7%2B-cc342d?style=flat-square&amp;logo=ruby&amp;logoColor=white" alt="Ruby &gt;= 2.7"></a>
  <a href="https://github.com/ydah/parselly/actions/workflows/test.yml"><img src="https://img.shields.io/github/actions/workflow/status/ydah/parselly/test.yml?style=flat-square&amp;branch=main&amp;label=CI" alt="CI status"></a>
</p>

<p align="center">
  <a href="https://ydah.github.io/parselly/">Website</a> · <a href="#installation">Installation</a> · <a href="#usage">Usage</a>
</p>

Pure Ruby CSS selector parser.

## Installation

```ruby
gem 'parselly'
```

```bash
bundle install
```

Or install it directly:

```bash
gem install parselly
```

Requires Ruby 2.7 or newer.

## Usage

These examples follow `main`. Some features, including `relative: true`, `nesting: true` and `source_range`, are unreleased.

```ruby
require 'parselly'

ast = Parselly.parse('article#main.content[data-state="open"] > a:hover')

ast.ids
#=> ["main"]

ast.attributes
#=> [{ name: "data-state", operator: "=", value: "open" }]

ast.pseudo_class_names
#=> ["hover"]

ast.specificity
#=> [1, 3, 2]
```

For a selector list, `specificities` returns each score in source order and `specificity` returns the highest score.

```ruby
list = Parselly.parse('a, #main, .card')
list.specificities
#=> [[0, 0, 1], [1, 0, 0], [0, 1, 0]]

list.specificity
#=> [1, 0, 0]
```

### Relative selectors

Use `relative: true` to parse the kind of selector list accepted inside `:has()`. By default, a leading combinator raises `Parselly::SyntaxError`.

```ruby
list = Parselly.parse('> img, + .card:nth-child(2n + 1 of .featured)', relative: true)
list.to_selector
#=> "> img, + .card:nth-child(2n+1 of .featured)"

list.specificities
#=> [[0, 0, 1], [0, 3, 0]]
```

### Nested selectors

Use `nesting: true` for a [nested style rule's selector list](https://www.w3.org/TR/css-nesting-1/). It accepts `&` and leading combinators. Pass the parent rule's highest score to include explicit and implied parent references in the specificity calculation. Each reference contributes zero when you omit `parent_specificity`.

```ruby
parent = Parselly.parse('article, #main')
rules = Parselly.parse('&:hover, > img, :where(&) .title', nesting: true)
rules.specificities(parent_specificity: parent.specificity)
#=> [[1, 1, 0], [1, 0, 1], [0, 1, 0]]

rules.specificity(parent_specificity: parent.specificity)
#=> [1, 1, 0]

rules.find_all(:nesting_selector).size
#=> 2
```

Only explicit `&` tokens appear in the tree. The parser takes a selector string without the surrounding style rule or declarations.

### Finding nodes in the source

Use `find_all` with a node type or a block. The arguments of `:dir()`, `:state()`, `:lang()` and `::part()` are separate `:argument` nodes, so their names stay out of `type_names`.

```ruby
source = 'button:dir(rtl):state(open)::part(icon label)'
ast = Parselly.parse(source)
ast.type_names
#=> ["button"]

part = ast.find_all(:pseudo_element_function).first
part.children.map(&:value)
#=> ["icon", "label"]

source.byteslice(part.source_range)
#=> "::part(icon label)"

ast.find_all { |node| node.value == 'state' }.first.to_selector
#=> ":state(open)"
```

`source_range` covers the entire node in the original input, with an exclusive byte end. It stays the same after edits and can be `nil` on manually created nodes. The `position` hash describes the opening token. For a recovered list, the range spans the first through last surviving selectors and can include invalid text between them.

Names in [custom highlights](https://drafts.csswg.org/css-pseudo-4/#highlight-selectors) and [view transitions](https://drafts.csswg.org/css-view-transitions-2/) also use `:argument` nodes. View transition classes have a `.` prefix and stay out of `classes`. Following the editors’ drafts, a lone `*` in these pseudo-elements is a `:wildcard_argument` with zero specificity. An escaped `\*` is a name.

```ruby
ast = Parselly.parse('p::highlight(*), ::view-transition-new(card.fade)')
ast.type_names
#=> ["p"]

ast.find_all(:argument).map(&:to_selector)
#=> ["card", ".fade"]

ast.specificities
#=> [[0, 0, 1], [0, 0, 1]]
```

The [heading pseudo-class](https://drafts.csswg.org/selectors-5/#headings) accepts a comma-separated list of integer levels. Each `:integer_argument` keeps the sign and digits as a string.

```ruby
Parselly.parse(':heading(1, 2, 3)').find_all(:integer_argument).map(&:value)
#=> ["1", "2", "3"]
```

### Errors and limits

Parselly checks selector syntax and the arguments of known functions. It accepts unknown pseudo names and some pseudo-element combinations that browsers reject, including `:not(::before)`. A comment between selector components counts as whitespace, so `div/* gap */.item` parses as `div .item`.

Strict parsing raises `Parselly::LexError` or `Parselly::SyntaxError` when the input falls outside this grammar. Both inherit from `Parselly::ParseError`. The exception's `error` hash includes a message, one-based line and column, and a zero-based byte offset in the original string.

When both offsets are available, `exception.source_range` returns `error[:offset]...error[:end_offset]`. An error pointing to the end of input has a zero-length range. Errors without an end offset, such as an invalid input encoding, return `nil` for the range.

With `tolerant: true`, the result keeps complete top-level selectors and reports one error per invalid entry in source order. A single incomplete selector can return its valid prefix. Check `success?` even when `ast` is present.

```ruby
result = Parselly.parse('a, div >, ???, :lang(en, "ja")', tolerant: true)
result.success?
#=> false

result.ast.to_selector
#=> "a, :lang(en, \"ja\")"

result.errors.map { |error| error[:offset] }
#=> [8, 10]
```

The optional limits raise `Parselly::ParseError` in strict mode. Tolerant mode returns a `Parselly::ParseResult` with errors. Its `ast` is `nil` when nothing can be recovered.

| Option | What it counts |
| --- | --- |
| `max_length` | Characters in the original input |
| `max_tokens` | Lexer tokens including the end-of-input token |
| `max_depth` | Tree levels with the selector list at level 1 |

The parser checks `max_length` before tokenization, `max_tokens` as it reads tokens and `max_depth` after building the tree. To limit work on long inputs, set a length or token limit alongside the depth limit.

### Editing and serialization

Use `freeze: true` to share a read-only tree and `deep_dup` to make an editable copy. Adding, moving or removing children updates parent links. The `descendants` array is read-only.

```ruby
original = Parselly.parse(%q(.caf\e9[type='button' i]), freeze: true)
original.to_selector(mode: :preserve)
#=> ".caf\\e9[type='button' i]"

copy = original.deep_dup
copy.find_all(:class_selector).first.value = 'active'
copy.to_selector
#=> ".active[type=\"button\" i]"

original.classes
#=> ["café"]
```

Use the default `to_selector` after editing values. The `:preserve` mode reuses stored raw names, escapes and quotes. Both modes normalize spacing and omit comments.

Use `Parselly.sanitize` to escape text for a CSS identifier.

```ruby
Parselly.sanitize('1st item')
#=> "\\31 st\\ item"
```

## Development

```bash
bin/setup
bundle exec rake
bundle exec rake build:check_parser
ITERATIONS=100 bundle exec rake benchmark
```

## License

MIT
