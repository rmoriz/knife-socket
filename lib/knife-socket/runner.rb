# frozen_string_literal: true

require 'open3'

module KnifeSocket
  # Everything that shells out to ssh lives here, so the tunnel logic can be
  # tested without a network.
  module Runner
    # Runs one ssh master connection with a SOCKS listener on a unix socket.
    #
    # `-M`/`-S` gives us `ssh -O check` for liveness and `ssh -O exit` for a
    # clean stop, so we never have to guess a pid. `BatchMode=yes` makes an
    # ssh that wants a passphrase fail immediately instead of hanging knife.
    class Ssh
      def initialize(settings, ssh_binary: '/usr/bin/ssh')
        @settings = settings
        @ssh_binary = ssh_binary
        @auth_error = false
      end

      def start
        _out, err, status = Open3.capture3(*start_command)
        @auth_error = err.match?(/Permission denied|Authentication failed|Host key verification failed/i)
        return true if status.success?

        raise Tunnel::StartError, "ssh failed (#{status.exitstatus}): #{err.strip}"
      end

      def check
        _out, _err, status = Open3.capture3(*check_command)
        status.success?
      end

      def stop
        Open3.capture3(*stop_command)
        true
      rescue SystemCallError
        true
      end

      def auth_error?
        @auth_error
      end

      private

      def start_command
        [@ssh_binary, '-f', '-n', '-N', '-M', '-S', @settings.control_path,
         '-D', @settings.socket_path,
         '-o', 'ExitOnForwardFailure=yes',
         '-o', 'ServerAliveInterval=15',
         '-o', 'ServerAliveCountMax=3',
         '-o', 'StreamLocalBindUnlink=yes',
         '-o', 'BatchMode=yes',
         '-o', 'ConnectTimeout=5',
         '-o', 'ConnectionAttempts=1',
         *@settings.ssh_options,
         "#{@settings.bastion_user}@#{@settings.bastion_host}"]
      end

      def check_command
        [@ssh_binary, '-O', 'check', '-S', @settings.control_path,
         "#{@settings.bastion_user}@#{@settings.bastion_host}"]
      end

      def stop_command
        [@ssh_binary, '-O', 'exit', '-S', @settings.control_path,
         "#{@settings.bastion_user}@#{@settings.bastion_host}"]
      end
    end
  end
end
