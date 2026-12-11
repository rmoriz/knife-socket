# frozen_string_literal: true

require 'test_helper'

class RunnerTest < Minitest::Test
  def setup
    @settings = KnifeSocket::Settings.from_knife(
      { bastion_host: 'bastion.example', bastion_user: 'chef' }, home: '/home/u'
    )
  end

  def command
    KnifeSocket::Runner::Ssh.new(@settings).send(:start_command)
  end

  def test_starts_a_master_with_a_socket_listener_and_a_control_socket
    line = command.join(' ')

    assert_includes line, '-M'
    assert_includes line, "-S #{@settings.control_path}"
    assert_includes line, "-D #{@settings.socket_path}"
    assert_includes line, 'ExitOnForwardFailure=yes'
    assert_includes line, 'StreamLocalBindUnlink=yes'
  end

  def test_gives_up_on_an_unreachable_bastion_instead_of_hanging
    line = command.join(' ')

    assert_includes line, 'ConnectTimeout=5'
    assert_includes line, 'ConnectionAttempts=1'
    assert_includes line, 'BatchMode=yes'
  end

  def test_keeps_the_destination_last
    assert_equal 'chef@bastion.example', command.last
  end
end
