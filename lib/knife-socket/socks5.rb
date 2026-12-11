# frozen_string_literal: true

require 'socket'
require 'timeout'
require 'ipaddr'

module KnifeSocket
  # Minimal SOCKS5 client (RFC 1928) that runs on a unix domain socket.
  #
  # `ssh -D <path>` listens on a unix socket and speaks the same protocol as on
  # a TCP port; this client performs the no-auth handshake and one CONNECT.
  # After `open` returns, the caller owns the stream and can wrap it in TLS.
  module Socks5
    class Error < StandardError; end
    class ConnectError < Error; end

    VERSION = 5
    NO_AUTH = 0
    AUTH_USER_PASS = 2
    CMD_CONNECT = 1
    ATYP_IPV4 = 1
    ATYP_DOMAIN = 3
    ATYP_IPV6 = 4

    module_function

    # Opens `path` and asks the SOCKS server to connect to `host`:`port`.
    # Returns the connected socket; raises Socks5::Error otherwise.
    def open(path:, host:, port:, timeout: 10)
      socket = nil
      completed = false
      Timeout.timeout(timeout) do
        socket = UNIXSocket.new(path)
        negotiate(socket)
        request_connect(socket, host, port)
      end
      completed = true
      socket
    rescue Timeout::Error
      raise Error, "timed out after #{timeout}s talking to #{path}"
    rescue SystemCallError, IOError => e
      raise Error, "#{path}: #{e.class}: #{e.message}"
    ensure
      # Every failure path closes the socket, including the Error raised by
      # negotiate/read_exact — a long-lived chef-client would otherwise leak one
      # descriptor per failed handshake.
      socket&.close unless completed
    end

    def negotiate(socket)
      socket.write([VERSION, 1, NO_AUTH].pack('C*'))
      ver, method = read_exact(socket, 2).bytes
      raise Error, "unexpected SOCKS version #{ver}" unless ver == VERSION
      return if method == NO_AUTH
      raise Error, 'server requires authentication' if method == AUTH_USER_PASS

      raise Error, format('no acceptable authentication method (0x%02x)', method)
    end

    def request_connect(socket, host, port)
      atyp, address = address_for(host)
      payload = [VERSION, CMD_CONNECT, 0, atyp].pack('C*') + address + [port].pack('n')
      socket.write(payload)

      ver, reply, _rsv, atyp = read_exact(socket, 4).bytes
      raise Error, "unexpected SOCKS reply version #{ver}" unless ver == VERSION

      skip_bound_address(socket, atyp)
      read_exact(socket, 2) # bound port, not needed
      return if reply.zero?

      raise ConnectError, format('connect failed: 0x%02x', reply)
    end

    # Picks the SOCKS address type for the target: IP literals are sent as
    # addresses (IPv6 in its 16-byte form), everything else as a domain name so
    # the bastion resolves it. Brackets around IPv6 literals are stripped.
    def address_for(host)
      bare = host.to_s.delete_prefix('[').delete_suffix(']')
      ip = begin
        IPAddr.new(bare)
      rescue IPAddr::Error
        nil
      end
      return [ATYP_IPV4, ip.hton] if ip&.ipv4?
      return [ATYP_IPV6, ip.hton] if ip&.ipv6?

      [ATYP_DOMAIN, [bare.bytesize].pack('C') + bare.b]
    end

    def skip_bound_address(socket, atyp)
      case atyp
      when ATYP_IPV4 then read_exact(socket, 4)
      when ATYP_IPV6 then read_exact(socket, 16)
      when ATYP_DOMAIN then read_exact(socket, read_exact(socket, 1).ord)
      else raise Error, format('unsupported address type 0x%02x', atyp)
      end
    end

    # Reads exactly `count` bytes: never buffers, so the caller sees the TLS
    # stream starting at the first byte after the reply.
    def read_exact(socket, count)
      data = socket.read(count)
      raise Error, 'connection closed during the SOCKS handshake' if data.nil? || data.bytesize < count

      data
    end
  end
end
