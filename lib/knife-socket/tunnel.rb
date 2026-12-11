# frozen_string_literal: true

require 'socket'

require 'knife-socket/runner'

module KnifeSocket
  # Owns the ssh master connection and its unix socket.
  #
  # Starting is serialised with flock, because two knife runs that start at
  # the same moment must end up with one master, not two. Liveness is decided
  # by an actual SOCKS greeting, not by the presence of the socket file: after
  # an ssh crash the file survives and ssh refuses to bind it again.
  class Tunnel
    class StartError < StandardError; end

    GREETING = [5, 1, 0].pack('C*')
    POLL_INTERVAL = 0.05
    PROBE_TIMEOUT = 0.5

    def initialize(settings, runner: Runner::Ssh.new(settings))
      @settings = settings
      @runner = runner
    end

    def ensure!
      @settings.prepare!
      File.open(@settings.lock_path, File::RDWR | File::CREAT, 0o600) do |lock|
        lock.flock(File::LOCK_EX)
        claim_target
        return self if alive?

        # A master that answers `ssh -O check` but not the SOCKS greeting is
        # still running: unlinking its control socket would orphan it forever,
        # so it gets stopped first.
        @runner.stop if @runner.check
        remove_stale_files
        @runner.start
        raise StartError, "bastion authentication failed for #{@settings.target}" if @runner.auth_error?

        wait_for_socket
      end
      self
    end

    def alive?
      return false unless @runner.check

      probe!
    end

    def stop!
      @runner.stop
      remove_stale_files
      true
    end

    def status
      { alive: alive?, socket_path: @settings.socket_path, control_path: @settings.control_path }
    end

    # A SOCKS greeting is the only honest liveness check: the socket file
    # exists after a dead master too.
    def probe!
      socket = UNIXSocket.new(@settings.socket_path)
      socket.write(GREETING)
      return false unless socket.wait_readable(PROBE_TIMEOUT)

      reply = socket.read(2)
      reply&.bytes == [5, 0]
    rescue SystemCallError, IOError
      false
    ensure
      socket&.close
    end

    private

    # Refuses to run against a directory another bastion claims.
    def claim_target
      marker = @settings.target_path
      if File.exist?(marker)
        existing = File.read(marker).strip
        unless existing == @settings.target
          raise ConfigError, "#{@settings.directory} belongs to #{existing}, not to #{@settings.target}; " \
                             'set knife[:socket_dir] per bastion'
        end
      else
        File.write(marker, @settings.target)
        File.chmod(0o600, marker)
      end
    end

    def wait_for_socket
      deadline = monotonic + @settings.timeout
      loop do
        if probe!
          # ssh creates the socket with 0600 already; enforce it anyway so a
          # different ssh version or umask cannot widen the permissions.
          File.chmod(0o600, @settings.socket_path)
          return true
        end
        raise StartError, "socket did not appear at #{@settings.socket_path}" if monotonic > deadline

        sleep POLL_INTERVAL
      end
    end

    def remove_stale_files
      [@settings.socket_path, @settings.control_path].each do |path|
        File.unlink(path) if File.symlink?(path) || File.exist?(path)
      rescue SystemCallError
        nil
      end
    end

    def monotonic
      Process.clock_gettime(Process::CLOCK_MONOTONIC)
    end
  end
end
