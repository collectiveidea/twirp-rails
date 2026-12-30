# frozen_string_literal: true

require "stringio"

module Twirp
  module Rails
    module Rack
      # Middleware that refuses a request body larger than its limit with
      # Twirp's malformed error, before Twirp reads and decodes the body.
      #
      # It measures what the body holds, not what its Content-Length says.
      # Rack doesn't promise that the input holds CONTENT_LENGTH bytes. A server
      # such as Puma reads exactly that many, but middleware ahead of this one
      # can replace the input and keep the old length.
      #
      # It refuses a body declared larger than the limit unread. It reads a
      # declared body in one read of its length plus one byte, and any other
      # body in chunks, to one byte past the limit at most. So it also refuses
      # a body that declares no length, or one that overruns its declaration.
      #
      # It hands the app a StringIO that holds the body. StringIO#read shares
      # that string, so Twirp's own read of the body doesn't copy it again.
      class RequestBodyLimit
        # IO#read(length) on a File or Tempfile input allocates length bytes before it reads.
        READ_CHUNK_BYTES = 64 * 1024
        private_constant :READ_CHUNK_BYTES

        # @param app [#call] the next Rack application in the stack
        # @param max_bytes [Integer] the most a request body may hold, in bytes
        def initialize(app, max_bytes)
          @app = app
          @max_bytes = max_bytes
        end

        # @param env [Hash] the Rack environment
        # @return [Array] the app's response, with a new input that holds the
        #   body, or a Twirp malformed error for a body over the limit
        def call(env)
          declared_bytes = env["CONTENT_LENGTH"]&.to_i
          return too_large if declared_bytes && declared_bytes > @max_bytes

          body = read_past_limit(env[::Rack::RACK_INPUT], declared_bytes)
          return too_large if body.bytesize > @max_bytes

          env[::Rack::RACK_INPUT] = StringIO.new(body)
          @app.call(env)
        end

        private

        def too_large
          message = I18n.t(
            "twirp.rails.request_body_too_large",
            max_bytes: @max_bytes,
            default: "Request body is larger than the limit of %{max_bytes} bytes"
          )
          Twirp::Service.error_response(Twirp::Error.malformed(message))
        end

        # @param input [IO, nil] the request body
        # @param declared_bytes [Integer, nil] the body's Content-Length, if it has one
        # @return [String] the body, read to one byte past the limit at most
        def read_past_limit(input, declared_bytes)
          return "".b unless input

          body = (declared_bytes && input.read(declared_bytes + 1)) || "".b
          while body.bytesize <= @max_bytes
            chunk = input.read([@max_bytes + 1 - body.bytesize, READ_CHUNK_BYTES].min)
            break unless chunk

            body << chunk
          end
          body
        end
      end
    end
  end
end
