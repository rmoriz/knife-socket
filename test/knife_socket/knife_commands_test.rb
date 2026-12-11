# frozen_string_literal: true

require 'test_helper'
require 'stringio'
require 'chef/knife/socket_start'
require 'chef/knife/socket_status'
require 'chef/knife/socket_stop'

class KnifeCommandsTest < Minitest::Test
  # Records what the commands ask the tunnel to do.
  class FakeTunnel
    attr_reader :calls
    attr_accessor :status

    def initialize(alive: true)
      @alive = alive
      @calls = []
      @status = { alive: alive, socket_path: '/x/socks.sock', control_path: '/x/ctl.sock' }
    end

    def alive?
      @alive
    end

    def ensure!
      @calls << :ensure
      @alive = true
      self
    end

    def stop!
      @calls << :stop
      @alive = false
      true
    end
  end

  # Minimal stand-in for Chef::UI: the commands only call #info.
  class RecordingUI
    attr_reader :output

    def initialize
      @output = +''
    end

    def info(message)
      @output << "#{message}\n"
    end
  end

  def teardown
    KnifeSocket.tunnel = nil
  end

  # Chef::Knife's ui is created once per class and keeps the original STDOUT,
  # so tests inject their own UI instead of relying on capture_io.
  def run_command(klass, tunnel)
    KnifeSocket.tunnel = tunnel
    command = klass.new
    ui = RecordingUI.new
    command.instance_variable_set(:@ui, ui)
    status = 0
    begin
      command.run
    rescue SystemExit => e
      status = e.status
    end
    [ui.output, status]
  end

  def test_status_prints_path_and_state
    out, status = run_command(Chef::Knife::SocketStatus, FakeTunnel.new(alive: true))

    assert_includes out, '/x/socks.sock'
    assert_includes out, 'alive'
    assert_equal 0, status
  end

  def test_status_exits_nonzero_when_the_tunnel_is_down
    out, status = run_command(Chef::Knife::SocketStatus, FakeTunnel.new(alive: false))

    assert_includes out, 'not running'
    assert_equal 1, status
  end

  def test_stop_calls_the_tunnel_and_reports_it
    fake = FakeTunnel.new
    out, = run_command(Chef::Knife::SocketStop, fake)

    assert_includes out, 'stopped'
    assert_equal [:stop], fake.calls
  end

  def test_start_brings_a_down_tunnel_up
    fake = FakeTunnel.new(alive: false)
    out, = run_command(Chef::Knife::SocketStart, fake)

    assert_includes out, 'started'
    assert_includes out, '/x/socks.sock'
    assert_equal [:ensure], fake.calls
  end

  def test_start_reports_an_existing_tunnel_without_touching_it
    fake = FakeTunnel.new(alive: true)
    out, = run_command(Chef::Knife::SocketStart, fake)

    assert_includes out, 'already running'
    assert_empty fake.calls
  end
end
