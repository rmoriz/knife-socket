# frozen_string_literal: true

require 'fileutils'

module KnifeSocket
  # Raised for configuration problems that cannot be fixed by retrying.
  class ConfigError < StandardError; end

  # Resolved configuration for the tunnel and its unix socket.
  #
  # Everything lives below one directory that is only accessible to the
  # current user: the SOCKS listener socket, the ssh control socket used for
  # `ssh -O check`/`ssh -O exit`, and the lock file that serialises starts.
  class Settings
    # macOS sun_path is 104 bytes including the terminator; keep a margin.
    SUN_PATH_LIMIT = 100

    attr_reader :directory, :socket_path, :control_path, :lock_path,
                :bastion_host, :bastion_user, :timeout, :ssh_options

    def self.from_knife(config, home: Dir.home, env: ENV)
      new(config || {}, home: home, env: env)
    end

    def initialize(config, home:, env:)
      @bastion_host = config[:bastion_host].to_s
      raise ConfigError, 'knife[:bastion_host] is not set' if @bastion_host.empty?

      @bastion_user = (config[:bastion_user] || env['USER']).to_s
      @directory = File.expand_path(config[:socket_dir] || File.join(home, '.cache', 'knife-socket'))
      @socket_path = File.join(@directory, 'socks.sock')
      @control_path = File.join(@directory, 'ctl.sock')
      @lock_path = File.join(@directory, 'tunnel.lock')
      @timeout = (config[:socket_timeout] || 10).to_f
      @ssh_options = Array(config[:ssh_options]).map(&:to_s)

      return if @socket_path.bytesize <= SUN_PATH_LIMIT

      raise ConfigError, "socket path #{@socket_path} exceeds the sun_path limit of #{SUN_PATH_LIMIT} bytes"
    end

    # Creates the directory and forces owner-only permissions on it.
    #
    # A directory that already exists with 0755 would otherwise expose the
    # socket to every local user, so the chmod is deliberate. Two exceptions:
    # a symlink is refused (chmod would follow it into someone else's tree),
    # and a directory we do not own is refused instead of being re-permissioned.
    def prepare!
      raise ConfigError, "#{@directory} is a symlink; refusing to change its permissions" if File.symlink?(@directory)

      if File.directory?(@directory)
        stat = File.stat(@directory)
        raise ConfigError, "#{@directory} is owned by uid #{stat.uid}, not by you" if stat.uid != Process.uid
      else
        FileUtils.mkdir_p(@directory)
      end

      File.chmod(0o700, @directory)
      self
    end

    # Records which bastion this directory belongs to. Two knife configs that
    # share a socket_dir would otherwise happily reuse each other's master,
    # because `ssh -O check` does not compare the destination.
    def target
      "#{@bastion_user}@#{@bastion_host}"
    end

    def target_path
      File.join(@directory, 'target')
    end
  end
end
