# frozen_string_literal: true

require 'chef/knife'
require 'knife-socket'

class Chef
  class Knife
    # `knife socket start` — brings the tunnel up, or reports that it is up.
    class SocketStart < Knife
      banner 'knife socket start (options)'
      category 'socket'

      def run
        tunnel = KnifeSocket.tunnel
        if tunnel.alive?
          ui.info('socket tunnel already running')
        else
          tunnel.ensure!
          ui.info("socket tunnel started on #{tunnel.status[:socket_path]}")
        end
      end
    end
  end
end
