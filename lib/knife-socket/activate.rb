# frozen_string_literal: true

require 'knife-socket'

# Entry point: `require 'knife-socket/activate'` from .chef/knife.rb.
#
# Chef has to be loaded already (knife itself), otherwise there is nothing to
# hook into and a silent no-op would be worse than a clear failure.
unless defined?(Chef::HTTP)
  raise LoadError, 'knife-socket/activate must be required after chef is loaded (from .chef/knife.rb)'
end

KnifeSocket.activate_chef!
