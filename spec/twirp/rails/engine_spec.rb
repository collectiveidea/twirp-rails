# frozen_string_literal: true

RSpec.describe Twirp::Rails::Engine do
  describe "its middleware" do
    let(:twirp) { Twirp::Rails::Configuration.new.tap { |config| config.middleware = [Rack::ETag] } }

    # Runs the engine's initializer against an empty stack, as an app with this configuration would.
    def middleware_configured_by(twirp)
      stack = ActionDispatch::MiddlewareStack.new
      app = Struct.new(:config).new(Struct.new(:twirp).new(twirp))
      initializer = described_class.initializers.find { |candidate| candidate.name == "twirp.configure" }
      initializer.bind(Struct.new(:middleware).new(stack)).run(app)
      stack.map { |middleware| [middleware.klass, middleware.args] }
    end

    it "leaves the request body cap out by default" do
      expect(middleware_configured_by(twirp)).to eq [
        [Twirp::Rails::Logger, [Rails.logger]],
        [Rack::ETag, []]
      ]
    end

    it "caps a request body at the limit the app sets, inside the logger and ahead of the app's middleware" do
      twirp.max_request_body_bytes = 1024

      expect(middleware_configured_by(twirp)).to eq [
        [Twirp::Rails::Logger, [Rails.logger]],
        [Twirp::Rails::Rack::RequestBodyLimit, [1024]],
        [Rack::ETag, []]
      ]
    end
  end
end
