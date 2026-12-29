# frozen_string_literal: true

require "net/http"
require "json"
require "uri"

# Client for Banco Central do Brasil's public SGS (Sistema Gerenciador de Séries
# Temporais) API — free, unauthenticated JSON endpoints for Selic, CDI, IPCA, and PTAX.
class Provider::BcbSgs
  BASE_URL = "https://api.bcb.gov.br/dados/serie/bcdata.sgs.%<code>d/dados/ultimos/1?formato=json"
  CACHE_TTL = 6.hours
  FAILURE_CACHE_TTL = 5.minutes

  SERIES = {
    selic_meta: { code: 432, unit: "% a.a." },
    cdi_annual: { code: 4389, unit: "% a.a." },
    ipca_monthly: { code: 433, unit: "% a.m." },
    ptax_usd: { code: 1, unit: "BRL" }
  }.freeze

  Indicator = Data.define(:key, :code, :value, :reference_date, :unit)

  def self.summary(fetch_live: false)
    new.summary(fetch_live:)
  end

  def summary(fetch_live: false)
    SERIES.filter_map do |key, meta|
      fetch_series(key, meta[:code], meta[:unit], fetch_live:)
    end
  end

  def fetch_series(key, code, unit, fetch_live: false)
    cache_key = "provider:bcb_sgs:v1:#{code}"
    cached = Rails.cache.read(cache_key)
    if !cached.nil? && !fetch_live
      return cached ? deserialize(cached) : nil
    end

    return nil unless fetch_live

    row = request_latest_point(code)
    unless row
      Rails.cache.write(cache_key, false, expires_in: FAILURE_CACHE_TTL)
      return nil
    end

    payload = {
      "key" => key.to_s,
      "code" => code,
      "value" => BigDecimal(row["valor"].to_s.tr(",", ".")).to_s("F"),
      "reference_date" => parse_bcb_date(row["data"])&.iso8601,
      "unit" => unit
    }
    Rails.cache.write(cache_key, payload, expires_in: CACHE_TTL)
    deserialize(payload)
  rescue StandardError => error
    Rails.logger.warn("[Provider::BcbSgs] Failed to fetch series #{code}: #{error.class}: #{error.message}")
    Rails.cache.write(cache_key, false, expires_in: FAILURE_CACHE_TTL)
    nil
  end

  private
    def request_latest_point(code)
      uri = URI.parse(format(BASE_URL, code: code))
      response = Net::HTTP.start(uri.host, uri.port, use_ssl: true, open_timeout: 3, read_timeout: 4) do |http|
        req = Net::HTTP::Get.new(uri.request_uri)
        req["Accept"] = "application/json"
        req["User-Agent"] = "Finance BCB SGS Client"
        http.request(req)
      end

      return nil unless response.is_a?(Net::HTTPSuccess)

      parsed = JSON.parse(response.body)
      row = parsed.is_a?(Array) ? parsed.last : nil
      row if row.is_a?(Hash) && row["valor"].present?
    end

    def parse_bcb_date(raw)
      Date.strptime(raw.to_s.strip, "%d/%m/%Y")
    rescue Date::Error
      nil
    end

    def deserialize(hash)
      Indicator.new(
        key: hash["key"].to_sym,
        code: hash["code"].to_i,
        value: BigDecimal(hash["value"].to_s),
        reference_date: hash["reference_date"] && Date.iso8601(hash["reference_date"]),
        unit: hash["unit"]
      )
    end
end
