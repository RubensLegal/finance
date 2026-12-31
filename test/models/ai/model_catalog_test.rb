require "test_helper"

class Ai::ModelCatalogTest < ActiveSupport::TestCase
  test "lists chat models from an OpenAI-compatible server without a key" do
    Rails.configuration.stubs(:app_mode).returns("self_hosted".inquiry)
    stub_request(:get, "http://localhost:20128/v1/models")
      .to_return(body: { data: [ { id: "models/b" }, { id: "a" }, { id: "text-embedding-3-small" } ] }.to_json)

    assert_equal %w[a b], catalog(base_url: "http://localhost:20128/v1").models
  end

  test "follows Anthropic's pages with its own headers" do
    headers = { "x-api-key" => "sk-test", "anthropic-version" => "2023-06-01" }
    stub_request(:get, "https://api.anthropic.com/v1/models?limit=1000").with(headers:)
      .to_return(body: { data: [ { id: "claude-b" } ], has_more: true, last_id: "claude-b" }.to_json)
    stub_request(:get, "https://api.anthropic.com/v1/models?after_id=claude-b&limit=1000").with(headers:)
      .to_return(body: { data: [ { id: "claude-a" } ], has_more: false }.to_json)

    assert_equal %w[claude-a claude-b], catalog(protocol: :anthropic, api_key: "sk-test").models
  end

  test "names why a list could not be read" do
    stub_request(:get, "https://api.openai.com/v1/models").to_return(status: 401)

    assert_equal :unauthorized, assert_raises(Ai::ModelCatalog::Error) { catalog(api_key: "bad").models }.reason
    assert_equal :missing_key, assert_raises(Ai::ModelCatalog::Error) { catalog.models }.reason
    assert_equal :disallowed_address,
      assert_raises(Ai::ModelCatalog::Error) { catalog(base_url: "http://169.254.169.254/v1").models }.reason
  end

  private
    def catalog(protocol: :compatible, **options)
      Ai::ModelCatalog.new(Ai::Config::Endpoint.new(name: "test", protocol:, **options))
    end
end
