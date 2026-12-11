# frozen_string_literal: true

require 'rake/testtask'
require 'rubocop/rake_task'
require 'bundler/gem_tasks'

Rake::TestTask.new(:test) do |t|
  t.libs = %w[lib test]
  t.pattern = 'test/knife_socket/**/*_test.rb'
  t.warning = false
  t.options = '--verbose'
end

Rake::TestTask.new('test:integration') do |t|
  t.libs = %w[lib test]
  t.pattern = 'test/integration/**/*_test.rb'
  t.warning = false
  t.options = '--verbose'
end

RuboCop::RakeTask.new

desc 'Unit tests and style checks (what CI runs)'
task default: %i[test rubocop]
