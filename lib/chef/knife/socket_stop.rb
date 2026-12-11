# frozen_string_literal: true

require 'chef/knife'
require 'knife-socket'

class Chef
  class Knife
    # `knife socket stop` — closes the master and removes its sockets.
    class SocketStop < Knife
      banner 'knife socket stop (options)'
      category 'socket'

      def run
        KnifeSocket.tunnel.stop!
        ui.info('socket tunnel stopped')
      end
    end
  end
end
