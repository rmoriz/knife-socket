# frozen_string_literal: true

require 'knife-socket/version'
require 'knife-socket/settings'
require 'knife-socket/socks5'
require 'knife-socket/transport'
require 'knife-socket/runner'
require 'knife-socket/tunnel'
require 'knife-socket/proxy'

module KnifeSocket
  class << self
    # The proxy used by the Chef hook; built from the knife config on first use.
    def proxy
      @proxy ||= Proxy.new(settings)
    end

    attr_writer :proxy, :tunnel, :settings

    # Tunnel used by `knife socket ...`; same settings as the proxy.
    def tunnel
      @tunnel ||= Tunnel.new(settings)
    end

    def settings
      @settings ||= Settings.from_knife(Chef::Config[:knife]).prepare!
    end

    # Installs the Chef::HTTP hook. Idempotent, so it is safe to call from both
    # activate.rb and a test.
    def activate_chef!
      require 'knife-socket/chef_hook'

      return if Chef::HTTP::BasicClient.ancestors.include?(ChefHook)

      Chef::HTTP::BasicClient.prepend(ChefHook)
    end
  end
end
