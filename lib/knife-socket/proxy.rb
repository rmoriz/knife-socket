# frozen_string_literal: true

require 'knife-socket/socks5'
require 'knife-socket/tunnel'

module KnifeSocket
  # Ties the tunnel to the SOCKS client: ensures the tunnel is up, then hands
  # out one socket per HTTP connection.
  class Proxy
    def initialize(settings, tunnel: Tunnel.new(settings))
      @settings = settings
      @tunnel = tunnel
    end

    def open_socket(host, port)
      @tunnel.ensure!
      Socks5.open(path: @settings.socket_path, host: host, port: port, timeout: @settings.timeout)
    end
  end
end
