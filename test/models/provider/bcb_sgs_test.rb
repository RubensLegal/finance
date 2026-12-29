# frozen_string_literal: true

require "test_helper"

class Provider::BcbSgsTest < ActiveSupport::TestCase
  setup do
    @original_cache = Rails.cache
    Rails.cache = ActiveSupport::Cache::MemoryStore.new
  end

  teardown do
    Rails.cache = @original_cache
  end

  test "fetches and caches Selic, CDI, IPCA, and PTAX from BCB SGS" do
    {
      432 => [ { "data" => "28/12/2026", "valor" => "14,25" } ],
      4389 => [ { "data" => "28/12/2026", "valor" => "14,15" } ],
      433 => [ { "data" => "01/11/2026", "valor" => "0,39" } ],
      1 => [ { "data" => "28/12/2026", "valor" => "5,87" } ]
    }.each do |code, payload|
      stub_request(:get, "https://api.bcb.gov.br/dados/serie/bcdata.sgs.#{code}/dados/ultimos/1?formato=json")
        .to_return(status: 200, body: payload.to_json, headers: { "Content-Type" => "application/json" })
    end

    assert_empty Provider::BcbSgs.summary(fetch_live: false)

    indicators = Provider::BcbSgs.summary(fetch_live: true)
    assert_equal 4, indicators.size
    selic = indicators.find { |i| i.key == :selic_meta }
    assert_equal BigDecimal("14.25"), selic.value
    assert_equal Date.new(2026, 12, 28), selic.reference_date

    # Subsequent non-live read hits cache without extra HTTP calls
    cached = Provider::BcbSgs.summary(fetch_live: false)
    assert_equal 4, cached.size
  end

  test "returns nil and caches failure sentinel when BCB endpoint fails" do
    req = stub_request(:get, "https://api.bcb.gov.br/dados/serie/bcdata.sgs.432/dados/ultimos/1?formato=json")
      .to_return(status: 503, body: "unavailable")

    provider = Provider::BcbSgs.new
    assert_nil provider.fetch_series(:selic_meta, 432, "% a.a.", fetch_live: true)
    assert_nil provider.fetch_series(:selic_meta, 432, "% a.a.", fetch_live: false)
    assert_requested req, times: 1
  end
end
