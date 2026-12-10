require 'bundler/gem_tasks'

require 'dotenv/tasks'

desc 'Run the test suite (with sus)'
task :test => :dotenv do
  sh 'sus'
end

task :default => :test
