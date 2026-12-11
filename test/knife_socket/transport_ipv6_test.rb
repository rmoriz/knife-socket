# frozen_string_literal: true

require 'test_helper'
require_relative '../support/tls_server'

class TransportIpv6Test < Minitest::Test
  def setup
    @server = TlsServer.new(cn: '::1', host: '::1')
  end

  def teardown
    @server.stop
  end

  def test_talks_to_an_ipv6_literal_without_sni
    client = Net::HTTP.new('::1', 443)
    client.use_ssl = true
    client.verify_mode = OpenSSL::SSL::VERIFY_NONE
    KnifeSocket::Transport.attach(client: client, proxy: proxy)

    client.start do |http|
      assert_nil tls_hostname(http)
      assert_equal '200', http.get('/nodes').code
    end
  end

  def test_talks_to_a_bracketed_ipv6_literal
    client = Net::HTTP.new('[::1]', 443)
    client.use_ssl = true
    client.verify_mode = OpenSSL::SSL::VERIFY_NONE
    KnifeSocket::Transport.attach(client: client, proxy: proxy)

    assert_equal '::1', client.address
    assert_equal '200', client.get('/nodes').code
  end

  private

  def tls_hostname(http)
    http.instance_variable_get(:@socket).io.hostname
  end

  def proxy
    port = @server.port
    proxy = Object.new
    proxy.define_singleton_method(:open_socket) { |_host, _port| TCPSocket.new('::1', port) }
    proxy
  end
end
