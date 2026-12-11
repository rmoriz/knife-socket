# frozen_string_literal: true

require 'test_helper'

class SettingsTest < Minitest::Test
  KNIFE = { bastion_host: 'chef.example', bastion_user: 'rmoriz' }.freeze

  def test_raises_config_error_naming_the_missing_key
    error = assert_raises(KnifeSocket::ConfigError) do
      KnifeSocket::Settings.from_knife({})
    end
    assert_match(/knife\[:bastion_host\]/, error.message)
  end

  def test_derives_all_paths_below_the_directory
    settings = KnifeSocket::Settings.from_knife(KNIFE, home: '/home/u')

    assert_equal '/home/u/.cache/knife-socket', settings.directory
    assert_equal '/home/u/.cache/knife-socket/socks.sock', settings.socket_path
    assert_equal '/home/u/.cache/knife-socket/ctl.sock', settings.control_path
    assert_equal '/home/u/.cache/knife-socket/tunnel.lock', settings.lock_path
  end

  def test_honours_socket_dir
    settings = KnifeSocket::Settings.from_knife(KNIFE.merge(socket_dir: '/tmp/ks'), home: '/home/u')
    assert_equal '/tmp/ks/socks.sock', settings.socket_path
  end

  def test_refuses_a_socket_path_beyond_the_sun_path_limit
    error = assert_raises(KnifeSocket::ConfigError) do
      KnifeSocket::Settings.from_knife(KNIFE.merge(socket_dir: "/#{'a' * 120}"), home: '/home/u')
    end
    assert_match(/sun_path/, error.message)
  end

  def test_tightens_an_existing_directory_to_owner_only
    Dir.mktmpdir do |dir|
      sub = File.join(dir, 'ks')
      Dir.mkdir(sub)
      File.chmod(0o755, sub)

      KnifeSocket::Settings.from_knife(KNIFE.merge(socket_dir: sub), home: dir).prepare!

      assert_equal 0o700, File.stat(sub).mode & 0o777
    end
  end

  def test_refuses_a_symlinked_directory
    Dir.mktmpdir do |dir|
      real = File.join(dir, 'real')
      Dir.mkdir(real)
      link = File.join(dir, 'link')
      File.symlink(real, link)

      error = assert_raises(KnifeSocket::ConfigError) do
        KnifeSocket::Settings.from_knife(KNIFE.merge(socket_dir: link), home: dir).prepare!
      end
      assert_match(/symlink/, error.message)
      assert_equal 0o755 & 0o777, File.stat(real).mode & 0o777
    end
  end

  def test_names_the_target_and_its_marker_file
    settings = KnifeSocket::Settings.from_knife(KNIFE, home: '/home/u')

    assert_equal 'rmoriz@chef.example', settings.target
    assert_equal '/home/u/.cache/knife-socket/target', settings.target_path
  end

  def test_creates_the_directory_0700_regardless_of_umask
    Dir.mktmpdir do |dir|
      sub = File.join(dir, 'new')
      old = File.umask(0o022)
      begin
        KnifeSocket::Settings.from_knife(KNIFE.merge(socket_dir: sub), home: dir).prepare!
      ensure
        File.umask(old)
      end

      assert_equal 0o700, File.stat(sub).mode & 0o777
    end
  end
end
