# frozen_string_literal: true

# Minitest 6 dropped minitest/mock, so tests use plain doubles.
require 'minitest/autorun'
require 'tmpdir'
require 'fileutils'
require 'net/http'
require 'openssl'

require 'knife-socket'
