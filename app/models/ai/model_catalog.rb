# The chat models a server offers, for the model picker in the AI hub. Takes an
# Ai::Config::Endpoint; OpenAI-compatible servers and Anthropic differ only in
# headers and paging.
class Ai::ModelCatalog
  Error = Class.new(StandardError) do
    attr_reader :reason

    def initialize(reason)
      @reason = reason
      super(reason.to_s)
    end
  end

  TIMEOUT = 10
  MAX_PAGES = 10
  # Model lists mix in models that can't hold a chat.
  NOT_CHAT = /embed|whisper|transcribe|tts|dall-e|moderation|rerank|audio|realtime|image/i

  def initialize(endpoint)
    @endpoint = endpoint
  end

  def models
    ids = anthropic? ? anthropic_ids : compatible_ids
    ids.map { _1.delete_prefix("models/") }.reject { _1.match?(NOT_CHAT) }.uniq.sort
  end

  private
    attr_reader :endpoint

    def anthropic? = endpoint.protocol == :anthropic

    def compatible_ids
      raise Error, :missing_key if endpoint.api_key.blank? && endpoint.base_url.blank?

      headers = Ai::Transport::Http.headers(endpoint)
      headers = headers.merge("Authorization" => "Bearer #{endpoint.api_key}") if endpoint.api_key.present?
      ids(get("#{Ai::Transport::Http.openai_base(endpoint)}/models", headers))
    end

    def anthropic_ids
      raise Error, :missing_key if endpoint.api_key.blank?

      base = (endpoint.base_url.presence || Ai::Transport::Anthropic::DEFAULT_BASE).delete_suffix("/")
      headers = Ai::Transport::Http.headers(endpoint).merge(
        "x-api-key" => endpoint.api_key,
        "anthropic-version" => Ai::Transport::Anthropic::API_VERSION
      )
      found = []
      params = { limit: 1000 }

      MAX_PAGES.times do
        page = get("#{base}/v1/models", headers, params)
        found.concat(ids(page))
        break unless page["has_more"] && page["last_id"].present?

        params = params.merge(after_id: page["last_id"])
      end

      found
    end

    def get(url, headers, params = {})
      raise Error, :disallowed_address unless Ai::EndpointUrlValidator.allowed?(url, resolve: true)

      response = Ai::Transport::Http.faraday(url, timeout: TIMEOUT).get(url, params, headers)
      raise Error, :unauthorized if response.status.in?([ 401, 403 ])
      raise Error, :http_error unless response.success?

      body = JSON.parse(response.body.to_s)
      raise Error, :invalid_response unless body.is_a?(Hash) && body["data"].is_a?(Array)

      body
    rescue Faraday::Error
      raise Error, :unreachable
    rescue JSON::ParserError
      raise Error, :invalid_response
    end

    def ids(body) = body["data"].filter_map { _1["id"].presence if _1.is_a?(Hash) }
end
