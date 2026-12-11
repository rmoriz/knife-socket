# frozen_string_literal: true

require 'socket'

# Minimal SOCKS5 server on a unix domain socket, for tests.
#
# It records every CONNECT request and answers with the configured reply.
# Every connection gets its own handler thread, because a client that hangs up
# right after the greeting (the liveness probe does) must not kill the
# listener.
class FakeSocks
  attr_reader :path, :requests

  def initialize(path, reply_code: 0, method: 0, delay: 0)
    @path = path
    @reply_code = reply_code
    @method = method
    @delay = delay
    @requests = Queue.new
    @server = UNIXServer.new(path)
    @thread = Thread.new do
      loop do
        client = @server.accept
        Thread.new(client) { |connection| handle(connection) }
      end
    rescue StandardError
      nil
    end
  end

  def stop
    @thread.kill
    @server.close
  end

  private

  def handle(client)
    sleep @delay
    ver, = client.read(3).bytes
    client.write([5, @method].pack('CC'))
    _ver, _cmd, _rsv, atyp = client.read(4).bytes
    host = read_host(client, atyp)
    port = client.read(2).unpack1('n')
    @requests << [ver, atyp, host, port]
    client.write([5, @reply_code, 0, 1, 0, 0, 0, 0, 0, 0].pack('CCCCCCCCCC'))
    client
  rescue StandardError
    nil
  ensure
    client&.close
  end

  def read_host(client, atyp)
    case atyp
    when 1 then client.read(4).bytes.join('.')
    when 4 then IPAddr.new_ntoh(client.read(16)).to_s
    when 3 then client.read(client.read(1).ord)
    else 'n/a'
    end
  end
end
