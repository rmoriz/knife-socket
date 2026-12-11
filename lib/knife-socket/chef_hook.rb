# frozen_string_literal: true

require 'knife-socket/transport'

module KnifeSocket
  # Prepended to Chef::HTTP::BasicClient, because that is the object Chef's
  # HTTP stack actually builds: Chef::HTTP#http_client returns a BasicClient,
  # never a Net::HTTP.
  #
  # `http_client_builder` is the one place that decides which Net::HTTP class
  # gets instantiated (plain Net::HTTP, or Net::HTTP.Proxy when a proxy is
  # configured). Returning a subclass whose constructor attaches the transport
  # matters because BasicClient#build_http_client calls `start` on the client
  # itself when keepalives are on — attaching afterwards would be too late.
  module ChefHook
    private

    def http_client_builder
      Transport.builder_for(super)
    end
  end
end
