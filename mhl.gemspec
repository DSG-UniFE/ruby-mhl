lib = File.expand_path('lib', __dir__)
$LOAD_PATH.unshift(lib) unless $LOAD_PATH.include?(lib)
require 'mhl/version'

Gem::Specification.new do |spec|
  spec.name          = 'mhl'
  spec.version       = MHL::VERSION
  spec.authors       = ['Mauro Tortonesi']
  spec.email         = ['mauro.tortonesi@unife.it']
  spec.description   = 'A Ruby Metaheuristics library'
  spec.summary       = 'A scientific library for Ruby that provides several metaheuristics'
  spec.homepage      = 'https://github.com/mtortonesi/ruby-mhl'
  spec.license       = 'MIT'

  spec.files         = `git ls-files`.split($/).reject { |x| x == '.gitignore' }
  spec.executables   = spec.files.grep(%r{^bin/}) { |f| File.basename(f) }
  spec.test_files    = spec.files.grep(%r{^(test|spec|features)/})
  spec.require_paths = ['lib']

  spec.required_ruby_version = '>= 3.2'

  spec.metadata = {
    'source_code_uri' => 'https://github.com/mtortonesi/ruby-mhl',
    'changelog_uri'   => 'https://github.com/mtortonesi/ruby-mhl/blob/master/CHANGELOG.md',
  }

  spec.add_dependency 'bitstring', '~> 1.0'
  spec.add_dependency 'concurrent-ruby', '~> 1.3'
  spec.add_dependency 'erv', '~> 0.4.0'
  # logger is no longer a default gem since Ruby 4.0
  spec.add_dependency 'logger', '>= 1.5'

  # benchmark (used by extra/benchmark) is no longer a default gem since Ruby 4.0
  spec.add_development_dependency 'benchmark'
  spec.add_development_dependency 'bundler', '>= 2.2.10'
  spec.add_development_dependency 'dotenv', '>= 2.5'
  spec.add_development_dependency 'minitest', '>= 5.16'
  spec.add_development_dependency 'minitest-spec-context', '~> 0.0.3'
  spec.add_development_dependency 'rake', '~> 13.0'
end
