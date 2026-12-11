# frozen_string_literal: true

require 'test_helper'

# Talks to the real bastion. Skipped unless KS_BASTION_HOST is set:
#
#   KS_BASTION_HOST=bastion.example KS_TARGET_HOST=chef.example \
#     KS_BASTION_USER=$USER rake test:integration
class BastionTest < Minitest::Test
  TARGET = ENV.fetch('KS_TARGET_HOST', 'chef.example')

  def setup
    skip 'KS_BASTION_HOST not set' unless ENV['KS_BASTION_HOST']

    @settings = KnifeSocket::Settings.from_knife(
      {
        bastion_host: ENV.fetch('KS_BASTION_HOST', nil),
        bastion_user: ENV['KS_BASTION_USER'] || ENV.fetch('USER', nil)
      }
    ).prepare!
    @tunnel = KnifeSocket::Tunnel.new(@settings)
    @proxy = KnifeSocket::Proxy.new(@settings, tunnel: @tunnel)
  end

  def teardown
    @tunnel&.stop!
  end

  def test_serves_two_parallel_requests_through_one_master
    @tunnel.ensure!

    codes = 2.times.map do
      Thread.new do
        client = Net::HTTP.new(TARGET, 443)
        client.use_ssl = true
        KnifeSocket::Transport.attach(client: client, proxy: @proxy)
        client.get('/').code
      end
    end.map(&:value)

    assert_equal %w[200 200], codes
    masters = `pgrep -fl "ssh .*-D #{@settings.socket_path}" 2>/dev/null`.lines
    assert_equal 1, masters.size, "expected one ssh master, got: #{masters.inspect}"
  end
end
