# frozen_string_literal: true

require 'test_helper'
require 'uri'
require 'chef/http'
require 'chef/http/basic_client'
require_relative '../support/tls_server'

# The hook has to sit on the object Chef really builds. Chef::HTTP#http_client
# returns a Chef::HTTP::BasicClient, never a Net::HTTP, so a test against a
# Net::HTTP-returning double would pass while real knife crashes.
class ChefHookTest < Minitest::Test
  def setup
    @server = TlsServer.new
    port = @server.port
    proxy = Object.new
    proxy.define_singleton_method(:open_socket) { |_host, _port| TCPSocket.new('127.0.0.1', port) }
    KnifeSocket.proxy = proxy
    KnifeSocket.activate_chef!
  end

  def teardown
    @server.stop
    KnifeSocket.proxy = nil
  end

  def basic_client
    Chef::HTTP::BasicClient.new(URI('https://chef.example:443'),
                                ssl_policy: Chef::HTTP::VerifyNoneSSLPolicy)
  end

  def test_routes_a_real_chef_basic_client_through_the_socket
    client = basic_client.send(:build_http_client)

    assert_kind_of Net::HTTP, client
    assert_equal '200', client.get('/nodes').code
    assert_includes @server.last_request, 'Host: chef.example'
  end

  def test_keeps_the_client_chefs_own_build_would_have_returned
    client = basic_client.send(:build_http_client)

    assert_equal 'chef.example', client.address
    assert_equal 443, client.port
    assert client.use_ssl?
  end

  def test_gives_every_client_its_own_connection_hook
    first = basic_client.send(:build_http_client)
    second = basic_client.send(:build_http_client)

    refute_same first, second
    refute_equal first.method(:timeouted_connect).owner,
                 second.method(:timeouted_connect).owner
  end

  def test_does_not_touch_process_global_socket_settings
    basic_client.send(:build_http_client)
    return unless TCPSocket.respond_to?(:socks_server)

    assert_nil TCPSocket.socks_server
    assert_nil TCPSocket.socks_port
  end
end
