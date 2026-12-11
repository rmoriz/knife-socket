# frozen_string_literal: true

require 'openssl'
require 'socket'

# Self-signed TLS server on 127.0.0.1 for transport tests.
#
# It records the request head and answers 200 with a fixed body.
class TlsServer
  attr_reader :port, :certificate, :last_request

  def initialize(cn: 'chef.example', host: '127.0.0.1')
    key = OpenSSL::PKey::RSA.new(2048)
    name = OpenSSL::X509::Name.parse("/CN=#{cn}")
    cert = OpenSSL::X509::Certificate.new
    cert.version = 2
    cert.serial = 1
    cert.subject = name
    cert.issuer = name
    cert.public_key = key.public_key
    cert.not_before = Time.now - 60
    cert.not_after = Time.now + 3600
    cert.sign(key, OpenSSL::Digest.new('SHA256'))
    @certificate = cert

    @context = OpenSSL::SSL::SSLContext.new
    @context.cert = cert
    @context.key = key

    @tcp = TCPServer.new(host, 0)
    @port = @tcp.addr[1]
    @thread = Thread.new { loop { serve(@tcp.accept) } }
  end

  def stop
    @thread.kill
    @tcp.close
  end

  private

  def serve(client)
    conn = OpenSSL::SSL::SSLSocket.new(client, @context)
    conn.sync_close = true
    conn.accept
    @last_request = +''
    while (chunk = conn.readpartial(4096))
      @last_request << chunk
      break if @last_request.include?("\r\n\r\n")
    end
    conn.write("HTTP/1.1 200 OK\r\nContent-Length: 2\r\nConnection: close\r\n\r\nok")
  rescue StandardError
    nil
  ensure
    conn&.close
  end
end
