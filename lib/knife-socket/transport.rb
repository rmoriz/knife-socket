# frozen_string_literal: true

require 'net/http'
require 'socket'

module KnifeSocket
  # Rewires a Net::HTTP client so that its connection is opened by our proxy.
  #
  # Net::HTTP asks for a socket in exactly one place, the private
  # `timeouted_connect`, and does everything else itself: TLS setup,
  # certificate verification, SNI and `post_connection_check`. Reimplementing
  # `connect` would duplicate that logic and drift with Ruby versions, so we
  # replace only `timeouted_connect` and leave the rest untouched.
  module Transport
    # The seam exists from net-http 0.9 on. Older versions (Ruby 3.1-3.4) open
    # the socket inline, where an override would be dead code and traffic would
    # silently bypass the bastion — refuse instead of degrading quietly.
    REQUIRED_NET_HTTP = '0.9'

    module_function

    def attach(client:, proxy:)
      ensure_seam!
      normalise_bracketed_address(client)
      client.define_singleton_method(:timeouted_connect) do |_address, _port|
        Transport.socket_for(proxy, @address, @port)
      end
      client
    end

    # net-http gained the seam in 0.9. Older versions open the socket inline,
    # where an override is dead code and traffic would silently bypass the
    # bastion - refuse loudly instead of degrading quietly.
    def ensure_seam!
      return if Net::HTTP.private_method_defined?(:timeouted_connect)

      raise ConfigError, <<~MESSAGE
        net-http >= #{REQUIRED_NET_HTTP} is required: the loaded net-http #{Net::HTTP::VERSION}
        has no Net::HTTP#timeouted_connect, so the socket route would be silently ignored.
        Add `gem 'net-http', '>= #{REQUIRED_NET_HTTP}'`.
      MESSAGE
    end

    # Memoised subclass of the builder BasicClient chose, so every client it
    # constructs is attached before Chef can start using it.
    def builder_for(base)
      @builders ||= {}
      @builders[base] ||= Class.new(base) do
        def initialize(*args)
          super
          Transport.attach(client: self, proxy: KnifeSocket.proxy)
        end
      end
    end

    # Returns the proxied socket, minus the one TCP-only operation Net::HTTP
    # performs on it: TCP_NODELAY, which an AF_UNIX socket answers with
    # Errno::EOPNOTSUPP. The socket stays a real IO, so OpenSSL can wrap it.
    def socket_for(proxy, address, port)
      socket = proxy.open_socket(address, port)
      socket.define_singleton_method(:setsockopt) { |*_args| 0 }
      socket
    end

    # Net::HTTP expects a bare literal ('::1') and only then skips SNI, as RFC
    # 6066 requires. Callers hand us what URI#host gives them, which keeps the
    # brackets ('[::1]').
    def normalise_bracketed_address(client)
      address = client.address
      return unless address.start_with?('[') && address.end_with?(']')

      client.instance_variable_set(:@address, address.delete_prefix('[').delete_suffix(']'))
    end
  end
end
