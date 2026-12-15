# frozen_string_literal: true

# A small HTTP/1.1 server on the standard library's socket, enough for one
# person's browser on the same PC: one request per connection
# (Connection: close), a thread per connection, bodies by Content-Length.
#
# webrick is not used: since Ruby 3.0 it is a gem of its own, not part of
# the standard library, and the editor should start on any PC that runs the
# app tools (which need only chunky_png).
require "socket"
require "uri"

module RpgEditor
  class Http
    Request = Struct.new(:method, :path, :query, :headers, :body, keyword_init: true)

    MAX_BODY = 16 * 1024 * 1024
    REASONS = { 200 => "OK", 204 => "No Content", 400 => "Bad Request", 403 => "Forbidden",
                404 => "Not Found", 405 => "Method Not Allowed", 409 => "Conflict",
                413 => "Payload Too Large", 422 => "Unprocessable Entity",
                500 => "Internal Server Error" }.freeze

    attr_reader :port

    # handler: called with a Request, returns [status, headers, body].
    def initialize(host, port, &handler)
      @server = TCPServer.new(host, port)
      @port = @server.addr[1]
      @handler = handler
    end

    def run
      loop do
        sock = @server.accept
        Thread.new(sock) { |s| serve(s) }
      end
    rescue IOError, Errno::EBADF
      nil # closed by stop
    end

    def stop
      @server.close
    end

    private

    def serve(sock)
      req = read_request(sock)
      return unless req

      status, headers, body = begin
        @handler.call(req)
      rescue StandardError => e
        warn "rpg_editor: #{e.class}: #{e.message}\n  #{e.backtrace.first(5).join("\n  ")}"
        [500, { "Content-Type" => "text/plain; charset=utf-8" }, "#{e.class}: #{e.message}"]
      end
      respond(sock, status, headers, body)
    rescue StandardError => e
      warn "rpg_editor: connection: #{e.class}: #{e.message}"
    ensure
      sock.close unless sock.closed?
    end

    def read_request(sock)
      line = sock.gets("\r\n", 8192)
      return nil unless line

      method, target, = line.split(" ", 3)
      return bad(sock, 400, "bad request line") unless method && target

      headers = {}
      while (h = sock.gets("\r\n", 8192))
        h = h.chomp("\r\n")
        break if h.empty?

        k, v = h.split(":", 2)
        headers[k.strip.downcase] = v.to_s.strip if v
      end
      len = headers["content-length"].to_i
      return bad(sock, 413, "body too large") if len > MAX_BODY

      body = len.positive? ? sock.read(len) : +""
      path, qs = target.split("?", 2)
      query = qs ? URI.decode_www_form(qs).to_h : {}
      Request.new(method: method.upcase, path: URI.decode_www_form_component(path),
                  query: query, headers: headers, body: body.to_s.force_encoding(Encoding::UTF_8))
    end

    def bad(sock, status, text)
      respond(sock, status, { "Content-Type" => "text/plain" }, text)
      nil
    end

    def respond(sock, status, headers, body)
      body = body.to_s.b
      out = +"HTTP/1.1 #{status} #{REASONS[status] || 'Status'}\r\n"
      headers.merge("Content-Length" => body.bytesize.to_s, "Connection" => "close",
                    "Cache-Control" => "no-store").each { |k, v| out << "#{k}: #{v}\r\n" }
      out << "\r\n"
      sock.write(out.b, body)
    end
  end
end
