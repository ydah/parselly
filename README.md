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

Strict parsing raises `Parselly::LexError` or `Parselly::SyntaxError` for invalid selectors:

```ruby
Parselly.parse('div >')
```

Use tolerant mode when you want a `Parselly::ParseResult` instead:

```ruby
result = Parselly.parse('div >', tolerant: true)

result.success?
#=> false

result.errors.first[:message]
#=> "Parse error: unexpected $end '' at 1:6"
```

Use `Parselly.sanitize` to escape text for a CSS identifier:

```ruby
Parselly.sanitize('1st item')
#=> "\\31 st\\ item"
```

## Development

```bash
bin/setup
bundle exec rake
```

## License

MIT
