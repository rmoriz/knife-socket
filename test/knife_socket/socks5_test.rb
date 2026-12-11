# frozen_string_literal: true

require 'test_helper'
require_relative '../support/fake_socks'

class Socks5Test < Minitest::Test
  def setup
    @dir = Dir.mktmpdir
    @path = File.join(@dir, 's.sock')
    @fake = FakeSocks.new(@path)
  end

  def teardown
    @fake.stop
    FileUtils.remove_entry(@dir)
  end

  def test_negotiates_no_auth_and_connects_by_domain_name
    socket = KnifeSocket::Socks5.open(path: @path, host: 'chef.example', port: 443)

    assert_equal [5, 3, 'chef.example', 443], @fake.requests.pop
  ensure
    socket&.close
  end

  def test_sends_ipv4_literals_as_ipv4_addresses
    socket = KnifeSocket::Socks5.open(path: @path, host: '192.0.2.5', port: 80)

    assert_equal [5, 1, '192.0.2.5', 80], @fake.requests.pop
  ensure
    socket&.close
  end

  def test_sends_ipv6_literals_as_ipv6_addresses
    socket = KnifeSocket::Socks5.open(path: @path, host: '2001:db8::1', port: 443)

    assert_equal [5, 4, '2001:db8::1', 443], @fake.requests.pop
  ensure
    socket&.close
  end

  def test_strips_brackets_from_ipv6_literals
    socket = KnifeSocket::Socks5.open(path: @path, host: '[2001:db8::1]', port: 443)

    assert_equal [5, 4, '2001:db8::1', 443], @fake.requests.pop
  ensure
    socket&.close
  end

  def test_raises_connect_error_with_the_reply_code
    restart_fake(reply_code: 5)

    error = assert_raises(KnifeSocket::Socks5::ConnectError) do
      KnifeSocket::Socks5.open(path: @path, host: 'x', port: 1)
    end
    assert_match(/0x05/, error.message)
  end

  def test_raises_when_the_server_requires_authentication
    restart_fake(method: 2)

    error = assert_raises(KnifeSocket::Socks5::Error) do
      KnifeSocket::Socks5.open(path: @path, host: 'x', port: 1)
    end
    assert_match(/authentication/, error.message)
  end

  def test_raises_when_the_socket_does_not_exist
    error = assert_raises(KnifeSocket::Socks5::Error) do
      KnifeSocket::Socks5.open(path: '/nonexistent/s.sock', host: 'x', port: 1)
    end
    assert_match(%r{/nonexistent/s\.sock}, error.message)
  end

  def test_times_out_when_the_server_never_answers
    restart_fake(delay: 5)

    error = assert_raises(KnifeSocket::Socks5::Error) do
      KnifeSocket::Socks5.open(path: @path, host: 'x', port: 1, timeout: 0.2)
    end
    assert_match(/timed out/, error.message)
  end

  def test_closes_the_socket_when_the_handshake_fails
    restart_fake(method: 2)
    before = open_descriptors

    20.times do
      KnifeSocket::Socks5.open(path: @path, host: 'x', port: 1)
    rescue KnifeSocket::Socks5::Error
      nil
    end

    assert_operator open_descriptors, :<=, before + 2
  end

  private

  def open_descriptors
    Dir.children('/dev/fd').size
  end

  def restart_fake(**)
    @fake.stop
    FileUtils.rm_f(@path)
    @fake = FakeSocks.new(@path, **)
  end
end
