# frozen_string_literal: true

require 'test_helper'
require_relative '../support/fake_socks'

class TunnelTest < Minitest::Test
  FAKE_SOCKS = File.expand_path('../support/fake_socks', __dir__)

  # Stands in for Runner::Ssh: a separately spawned process holds a real SOCKS
  # listener, so the socket outlives the process that asked for it — the same
  # way `ssh -f` does. Spawning (not forking) keeps the tunnel lock out of the
  # child, which `fork` would inherit and hold forever. Calls are counted in a
  # file.
  class FakeRunner
    attr_accessor :auth_error

    def initialize(settings, counter:, pid_path:, delay: 0)
      @settings = settings
      @counter = counter
      @pid_path = pid_path
      @delay = delay
      @auth_error = false
    end

    def start
      File.write(@counter, "#{File.read(@counter)}start\n")
      sleep @delay
      spawn_keeper
      wait_for_socket
      true
    end

    def check
      File.socket?(@settings.socket_path)
    end

    def stop
      pid = File.exist?(@pid_path) ? File.read(@pid_path).to_i : 0
      kill(pid) if pid.positive?
      File.write(@counter, "#{File.read(@counter)}stop\n")
      true
    end

    def auth_error?
      @auth_error
    end

    private

    def spawn_keeper
      script = "require #{FAKE_SOCKS.inspect}; FakeSocks.new(ARGV[0]); sleep 60"
      pid = Process.spawn(RbConfig.ruby, '-e', script, @settings.socket_path, pgroup: true)
      File.write(@pid_path, pid.to_s)
      Process.detach(pid)
    end

    def wait_for_socket
      100.times do
        return true if File.socket?(@settings.socket_path)

        sleep 0.05
      end
      false
    end

    def kill(pid)
      Process.kill('TERM', pid)
      Process.wait(pid)
    rescue Errno::ESRCH, Errno::ECHILD
      nil
    end
  end

  def setup
    @dir = Dir.mktmpdir
    @counter = File.join(@dir, 'calls.log')
    @pid_path = File.join(@dir, 'keeper.pid')
    File.write(@counter, '')
    @settings = settings_with(socket_timeout: 0.5)
  end

  def teardown
    kill_keeper
    FileUtils.remove_entry(@dir)
  end

  def settings_with(**overrides)
    KnifeSocket::Settings.from_knife(
      { bastion_host: 'chef.example', bastion_user: 'u', socket_dir: File.join(@dir, 'ks') }.merge(overrides),
      home: @dir
    ).prepare!
  end

  def runner(delay: 0)
    FakeRunner.new(@settings, counter: @counter, pid_path: @pid_path, delay: delay)
  end

  def build(fake)
    KnifeSocket::Tunnel.new(@settings, runner: fake)
  end

  def calls
    File.read(@counter)
  end

  def kill_keeper
    return unless File.exist?(@pid_path)

    pid = File.read(@pid_path).to_i
    Process.kill('TERM', pid) if pid.positive?
  rescue Errno::ESRCH
    nil
  end

  def test_reuses_a_live_tunnel_instead_of_spawning
    build(runner).ensure!
    File.write(@counter, '')

    build(runner).ensure!

    refute_includes calls, 'start'
  end

  def test_spawns_exactly_one_master_under_concurrent_start
    settings = @settings
    counter = @counter
    pid_path = @pid_path
    pids = 3.times.map do
      fork do
        fake = FakeRunner.new(settings, counter: counter, pid_path: pid_path, delay: 0.2)
        KnifeSocket::Tunnel.new(settings, runner: fake).ensure!
        exit!(0)
      end
    end
    pids.each { |pid| Process.wait(pid) }

    assert_equal 1, calls.scan('start').size
  end

  def test_stops_a_half_dead_master_instead_of_orphaning_it
    # A listener that never answers: `check` says alive, the SOCKS probe does
    # not. Unlinking its control socket here would orphan the master forever.
    server = UNIXServer.new(@settings.socket_path)
    fake = runner
    def fake.check = true

    build(fake).ensure!

    assert_equal 1, calls.scan('stop').size
    assert_equal 1, calls.scan('start').size
  ensure
    server&.close
  end

  def test_refuses_a_directory_that_belongs_to_another_bastion
    build(runner).ensure!
    other = KnifeSocket::Settings.from_knife(
      { bastion_host: 'other.example', bastion_user: 'u', socket_dir: @settings.directory },
      home: @dir
    ).prepare!

    error = assert_raises(KnifeSocket::ConfigError) do
      KnifeSocket::Tunnel.new(other, runner: runner).ensure!
    end
    assert_match(/chef\.example/, error.message)
    assert_match(/other\.example/, error.message)
  end

  def test_replaces_a_stale_socket_file
    File.write(@settings.socket_path, '')

    build(runner).ensure!

    assert_equal 1, calls.scan('start').size
    assert File.socket?(@settings.socket_path)
  end

  def test_times_out_with_start_error_when_the_socket_never_appears
    fake = runner
    def fake.start = true

    error = assert_raises(KnifeSocket::Tunnel::StartError) { build(fake).ensure! }
    assert_match(/did not appear/, error.message)
  end

  def test_fails_fast_when_the_runner_reports_an_auth_failure
    fake = runner
    fake.auth_error = true
    def fake.start = true

    error = assert_raises(KnifeSocket::Tunnel::StartError) { build(fake).ensure! }
    assert_match(/authentication/, error.message)
  end

  def test_keeps_socket_and_directory_user_only
    build(runner).ensure!

    assert_equal 0o700, File.stat(@settings.directory).mode & 0o777
    assert_equal 0o600, File.stat(@settings.socket_path).mode & 0o777
  end

  def test_stop_calls_the_runner_and_removes_the_socket
    tunnel = build(runner)
    tunnel.ensure!
    tunnel.stop!

    assert_includes calls, 'stop'
    refute File.exist?(@settings.socket_path)
  end
end
