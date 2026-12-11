# frozen_string_literal: true

require 'test_helper'
require_relative '../support/tls_server'

class TransportTest < Minitest::Test
  def setup
    @server = TlsServer.new
  end

  def teardown
    @server.stop
  end

  def test_sends_the_request_with_host_header
    client = https_client('chef.example')
    client.verify_mode = OpenSSL::SSL::VERIFY_NONE
    KnifeSocket::Transport.attach(client: client, proxy: tcp_proxy(@server.port))

    assert_equal '200', client.get('/nodes').code
    assert_includes @server.last_request, 'Host: chef.example'
  end

  def test_sets_sni_to_the_client_address
    client = https_client('chef.example')
    client.verify_mode = OpenSSL::SSL::VERIFY_NONE
    KnifeSocket::Transport.attach(client: client, proxy: tcp_proxy(@server.port))

    client.start do |http|
      assert_equal 'chef.example', tls_hostname(http)
      assert_equal '200', http.get('/nodes').code
    end
  end

  def test_verifies_the_peer_against_the_configured_store
    client = https_client('chef.example')
    client.cert_store = store_with(@server.certificate)
    client.verify_mode = OpenSSL::SSL::VERIFY_PEER
    KnifeSocket::Transport.attach(client: client, proxy: tcp_proxy(@server.port))

    assert_equal '200', client.get('/nodes').code
  end

  def test_rejects_a_peer_outside_the_configured_store
    client = https_client('chef.example')
    client.cert_store = OpenSSL::X509::Store.new
    client.verify_mode = OpenSSL::SSL::VERIFY_PEER
    KnifeSocket::Transport.attach(client: client, proxy: tcp_proxy(@server.port))

    assert_raises(OpenSSL::SSL::SSLError) { client.get('/nodes') }
  end

  def test_skips_sni_when_the_address_is_an_ip
    client = https_client('127.0.0.1')
    client.verify_mode = OpenSSL::SSL::VERIFY_NONE
    KnifeSocket::Transport.attach(client: client, proxy: tcp_proxy(@server.port))

    client.start do |http|
      assert_nil tls_hostname(http)
      assert_equal '200', http.get('/nodes').code
    end
  end

  def test_refuses_to_run_on_net_http_without_the_seam
    singleton = Net::HTTP.singleton_class
    original = singleton.instance_method(:private_method_defined?)
    singleton.define_method(:private_method_defined?) do |name|
      name == :timeouted_connect ? false : original.bind_call(self, name)
    end

    client = https_client('chef.example')
    error = assert_raises(KnifeSocket::ConfigError) do
      KnifeSocket::Transport.attach(client: client, proxy: tcp_proxy(@server.port))
    end
    assert_match(/net-http >= 0\.9/, error.message)
  ensure
    singleton.define_method(:private_method_defined?, original) if original
  end

  def test_normalises_a_bracketed_ipv6_address
    client = https_client('[::1]')
    client.verify_mode = OpenSSL::SSL::VERIFY_NONE
    KnifeSocket::Transport.attach(client: client, proxy: tcp_proxy(@server.port))

    assert_equal '::1', client.address
  end

  private

  def https_client(address, port = 443)
    client = Net::HTTP.new(address, port)
    client.use_ssl = true
    client
  end

  def tls_hostname(http)
    http.instance_variable_get(:@socket).io.hostname
  end

  def store_with(certificate)
    store = OpenSSL::X509::Store.new
    store.add_cert(certificate)
    store
  end

  def tcp_proxy(port)
    proxy = Object.new
    proxy.define_singleton_method(:open_socket) { |_host, _port| TCPSocket.new('127.0.0.1', port) }
    proxy
  end
end
