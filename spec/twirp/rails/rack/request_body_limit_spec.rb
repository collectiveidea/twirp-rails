# frozen_string_literal: true

require "objspace"

RSpec.describe Twirp::Rails::Rack::RequestBodyLimit do
  # The app answers with what it reads of the body.
  subject(:middleware) { described_class.new(->(env) { [200, {}, [env[Rack::RACK_INPUT].read]] }, limit) }

  let(:limit) { 16 }
  let(:path) { "/twirp.example.haberdasher.Haberdasher/MakeHat" }
  let(:refusal) { [400, '{"code":"malformed","msg":"Request body is larger than the limit of 16 bytes"}'] }

  # A nil content_length sends no Content-Length, which Rack allows.
  def call(content_length: input.size.to_s)
    env = Rack::MockRequest.env_for(path, method: "POST", input: input)
    content_length ? env["CONTENT_LENGTH"] = content_length : env.delete("CONTENT_LENGTH")
    status, _headers, body = middleware.call(env)
    [status, body.join]
  end

  context "with a body of exactly the limit" do
    let(:body) { "a" * limit }
    let(:input) { StringIO.new(body) }

    it "hands the app the whole body, declared or not", :aggregate_failures do
      expect(call).to eq [200, body]
      input.rewind
      expect(call(content_length: nil)).to eq [200, body]
    end
  end

  context "with an empty body" do
    let(:input) { StringIO.new("") }

    it "hands the app an empty body" do
      expect(call).to eq [200, ""]
    end
  end

  context "with no input at all, which Rack 3.1 allows" do
    it "hands the app an empty body" do
      env = Rack::MockRequest.env_for(path, method: "POST")
      env.delete(Rack::RACK_INPUT)

      expect(middleware.call(env)).to eq [200, {}, [""]]
    end
  end

  context "with an input that can't rewind, which Rack 3 allows" do
    let(:input) { Class.new(StringIO) { undef_method :rewind }.new("a" * limit) }

    it "hands the app the whole body" do
      expect(call).to eq [200, "a" * limit]
    end
  end

  context "with a limit of more than one 64 KiB chunk" do
    let(:limit) { 200_000 }
    let(:input) do
      Class.new(StringIO) do
        attr_reader :lengths

        def read(length = nil, buffer = nil)
          (@lengths ||= []) << length
          super
        end
      end.new("a" * limit)
    end

    it "asks the input for a declared body in one read of its length plus one byte", :aggregate_failures do
      expect(call).to eq [200, "a" * limit]
      expect(input.lengths).to eq [limit + 1, 1]
    end

    it "asks the input for any other body at most 64 KiB at a time", :aggregate_failures do
      expect(call(content_length: nil)).to eq [200, "a" * limit]
      expect(input.lengths).to all(be <= 64 * 1024)
    end
  end

  context "with a body one byte over the limit" do
    let(:input) { StringIO.new("a" * (limit + 1)) }

    it "refuses it as malformed" do
      expect(call).to eq refusal
    end
  end

  context "with the app's own messages for a body over the limit" do
    let(:input) { StringIO.new("a" * (limit + 1)) }

    around do |example|
      original_backend = I18n.backend
      I18n.backend = I18n::Backend::Simple.new
      I18n.available_locales = [:en, :es, :fr]
      I18n.backend.store_translations(:en, twirp: {rails: {request_body_too_large: "Send %{max_bytes} bytes or fewer"}})
      I18n.backend.store_translations(:es, twirp: {rails: {request_body_too_large: "Envía %{max_bytes} bytes o menos"}})
      example.run
    ensure
      I18n.backend = original_backend
      I18n.available_locales = nil
    end

    it "refuses it with the app's message in the default locale" do
      expect(call).to eq [400, '{"code":"malformed","msg":"Send 16 bytes or fewer"}']
    end

    it "refuses it with the app's message in the current locale" do
      expect(I18n.with_locale(:es) { call }).to eq [400, '{"code":"malformed","msg":"Envía 16 bytes o menos"}']
    end

    it "refuses it with the gem's message in a locale the app has no message for" do
      expect(I18n.with_locale(:fr) { call }).to eq refusal
    end
  end

  context "with a Content-Length over the limit" do
    let(:input) { StringIO.new("a") }

    it "refuses it unread, whatever the body holds", :aggregate_failures do
      expect(call(content_length: (limit + 1).to_s)).to eq refusal
      expect(input.pos).to eq 0
    end
  end

  context "with a body over the limit that declares no length" do
    let(:input) { StringIO.new("a" * (limit + 100)) }

    it "refuses it once it reads past the limit, and reads no further", :aggregate_failures do
      expect(call(content_length: nil)).to eq refusal
      expect(input.pos).to eq limit + 1
    end
  end

  context "with a body that overruns a Content-Length within the limit" do
    let(:input) { StringIO.new("a" * (limit + 1)) }

    it "refuses it on what it holds, not on what it declared" do
      expect(call(content_length: "2")).to eq refusal
    end
  end

  context "with a Content-Length that isn't a number" do
    let(:input) { StringIO.new("a" * (limit + 1)) }

    it "measures the body instead, and refuses one over the limit" do
      expect(call(content_length: "lots")).to eq refusal
    end
  end

  context "with an input that hands the body over a little at a time, which Rack allows" do
    let(:short_reads) do
      Class.new(StringIO) do
        def read(length = nil, buffer = nil)
          super(length && [length, 4].min, buffer)
        end
      end
    end

    context "when the body is within the limit" do
      let(:input) { short_reads.new("a" * limit) }

      it "reads on to the end of it, declared or not", :aggregate_failures do
        expect(call).to eq [200, "a" * limit]
        input.rewind
        expect(call(content_length: nil)).to eq [200, "a" * limit]
      end
    end

    context "when the body is over the limit" do
      let(:input) { short_reads.new("a" * (limit + 1)) }

      it "reads on past the limit and refuses it" do
        expect(call(content_length: nil)).to eq refusal
      end
    end
  end

  context "in front of a Twirp service" do
    let(:limit) { 1024 * 1024 }
    let(:input) { StringIO.new('{"inches":24}'.ljust(limit)) }
    let(:service) do
      handler = Class.new do
        def make_hat(size, _env)
          Twirp::Example::Haberdasher::Hat.new(inches: size.inches)
        end
      end
      Twirp::Example::Haberdasher::HaberdasherService.new(handler.new)
    end

    # Records what each read of io returns.
    def reads_of(io)
      [].tap do |reads|
        allow(io).to receive(:read).and_wrap_original { |read, *args| read.call(*args).tap { |bytes| reads << bytes } }
      end
    end

    it "reads a declared body once, and Twirp's own read of it shares that string", :aggregate_failures do
      middleware_reads = reads_of(input)
      twirp_reads = []
      app = lambda do |env|
        twirp_reads = reads_of(env[Rack::RACK_INPUT])
        service.call(env)
      end
      env = Rack::MockRequest.env_for(path, method: "POST", input: input)
      env["CONTENT_TYPE"] = "application/json"

      expect(described_class.new(app, limit).call(env).first).to eq 200
      expect(middleware_reads.compact.map(&:bytesize)).to eq [limit]
      expect(twirp_reads.map(&:bytesize)).to eq [limit]
      # ObjectSpace.memsize_of counts the bytes a string owns, and not the bytes it shares with another string.
      expect(ObjectSpace.memsize_of(twirp_reads.first)).to be < 1024
      expect(ObjectSpace.memsize_of("".b << twirp_reads.first)).to be > limit
    end
  end
end
