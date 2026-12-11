# frozen_string_literal: true

require_relative 'lib/knife-socket/version'

Gem::Specification.new do |spec|
  spec.name = 'knife-socket'
  spec.version = KnifeSocket::VERSION
  spec.authors = ['Roland Moriz']
  spec.email = ['roland@moriz.de']

  spec.summary = 'Route knife traffic through a user-private unix socket tunnel.'
  spec.description = 'Replaces knife-bastion: one SSH master keeps a SOCKS5 listener ' \
                     'on a unix domain socket, and Chef::HTTP talks through it. No TCP port, ' \
                     'no process-global socket state.'
  spec.homepage = 'https://github.com/rmoriz/knife-socket'
  spec.license = 'Apache-2.0'
  spec.required_ruby_version = '>= 3.2'
  spec.metadata['rubygems_mfa_required'] = 'true'
  spec.metadata['source_code_uri'] = 'https://github.com/rmoriz/knife-socket'
  spec.metadata['bug_tracker_uri'] = 'https://github.com/rmoriz/knife-socket/issues'

  spec.files = Dir['lib/**/*.rb'] + %w[README.md AGENTS.md LICENSE]
  spec.require_paths = ['lib']

  spec.add_dependency 'chef', '>= 18'
  # The socket hook needs Net::HTTP#timeouted_connect, which net-http gained in
  # 0.9.0 (Ruby 3.5+bundled). Pinning it keeps older Rubies from silently
  # bypassing the bastion.
  spec.add_dependency 'net-http', '>= 0.9'
end
