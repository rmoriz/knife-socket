# frozen_string_literal: true

require 'chef/knife'
require 'knife-socket'

class Chef
  class Knife
    # `knife socket status` — shows paths and whether the master answers.
    class SocketStatus < Knife
      banner 'knife socket status (options)'
      category 'socket'

      def run
        status = KnifeSocket.tunnel.status
        ui.info("socket:  #{status[:socket_path]}")
        ui.info("control: #{status[:control_path]}")
        ui.info("state:   #{status[:alive] ? 'alive' : 'not running'}")
        exit(1) unless status[:alive]
      end
    end
  end
end
