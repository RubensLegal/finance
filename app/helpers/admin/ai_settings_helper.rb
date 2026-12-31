# frozen_string_literal: true

module Admin
  module AiSettingsHelper
    # A pill's color says where the family's data goes, and nothing else.
    DATA_DESTINATION_TONES = { local: :success, third_party: :warning, depends: :neutral }.freeze

    def data_destination_pill(destination)
      render DS::Pill.new(
        label: t("admin.ai_settings.data_destination.#{destination}.label"),
        tone: DATA_DESTINATION_TONES.fetch(destination),
        marker: false,
        show_dot: true
      )
    end

    def ai_provider_presets
      [
        {
          key: :openai,
          provider: "openai",
          base_url: "",
          model: "gpt-4.1",
          context_window: 128_000,
          json_mode: "",
          vector_store: "openai",
          embedding_base_url: "",
          embedding_model: "text-embedding-3-small",
          embedding_dimensions: 1536,
          destination: :third_party,
          icon: "sparkles",
          docs_url: "https://platform.openai.com/api-keys"
        },
        {
          key: :gemini,
          provider: "openai",
          base_url: "https://generativelanguage.googleapis.com/v1beta/openai",
          model: "gemini-2.5-flash",
          context_window: 100_000,
          json_mode: "",
          vector_store: "pgvector",
          embedding_base_url: "https://generativelanguage.googleapis.com/v1beta/openai",
          embedding_model: "gemini-embedding-001",
          embedding_dimensions: 3072,
          destination: :third_party,
          icon: "zap",
          docs_url: "https://aistudio.google.com/apikey"
        },
        {
          key: :xai,
          provider: "openai",
          base_url: "https://api.x.ai/v1",
          model: "grok-4-fast-reasoning",
          context_window: 128_000,
          json_mode: "",
          vector_store: "pgvector",
          embedding_base_url: nil,
          embedding_model: nil,
          embedding_dimensions: nil,
          destination: :third_party,
          icon: "cpu",
          docs_url: "https://console.x.ai"
        },
        {
          key: :anthropic,
          provider: "anthropic",
          base_url: "",
          model: "claude-sonnet-4-6",
          context_window: 200_000,
          json_mode: "",
          vector_store: "pgvector",
          embedding_base_url: nil,
          embedding_model: nil,
          embedding_dimensions: nil,
          destination: :third_party,
          icon: "bot",
          docs_url: "https://console.anthropic.com/settings/keys"
        },
        {
          key: :openrouter,
          provider: "openai",
          base_url: "https://openrouter.ai/api/v1",
          model: "google/gemini-2.5-flash",
          context_window: 100_000,
          json_mode: "",
          vector_store: "pgvector",
          embedding_base_url: "https://openrouter.ai/api/v1",
          embedding_model: "openai/text-embedding-3-small",
          embedding_dimensions: 1536,
          destination: :third_party,
          icon: "globe",
          docs_url: "https://openrouter.ai/keys"
        },
        {
          key: :omniroute,
          provider: "openai",
          base_url: "http://localhost:20128/v1",
          model: "auto",
          context_window: 32_000,
          json_mode: "",
          vector_store: "pgvector",
          embedding_base_url: nil,
          embedding_model: nil,
          embedding_dimensions: nil,
          destination: :third_party,
          icon: "route",
          docs_url: "http://localhost:20128"
        },
        {
          key: :ollama,
          provider: "openai",
          base_url: "http://localhost:11434/v1",
          model: "qwen3:8b",
          context_window: 8_192,
          json_mode: "",
          vector_store: "pgvector",
          embedding_base_url: "http://localhost:11434/v1",
          embedding_model: "mxbai-embed-large",
          embedding_dimensions: 1024,
          destination: :local,
          icon: "server",
          docs_url: "https://ollama.com/library"
        }
      ]
    end

    # Shown before anyone asks the server for its list. A custom server has none.
    def ai_model_suggestions
      {
        openai: %w[gpt-4.1 gpt-4.1-mini gpt-4o-mini],
        anthropic: [ Provider::Anthropic::DEFAULT_MODEL, "claude-sonnet-5-6", "claude-opus-5-6", "claude-haiku-5-5" ],
        gemini: %w[gemini-2.5-flash gemini-2.5-pro gemini-2.5-flash-lite],
        xai: %w[grok-4-fast-reasoning],
        openrouter: %w[google/gemini-2.5-flash google/gemini-2.5-pro],
        omniroute: %w[auto],
        ollama: %w[qwen3:8b]
      }
    end

    def preset_button_data(preset)
      title = t("admin.ai_settings.provider_presets.items.#{preset[:key]}.title")
      {
        action: "ai-provider-preset#apply",
        provider: preset[:provider],
        base_url: preset[:base_url],
        model: preset[:model],
        context_window: preset[:context_window],
        json_mode: preset[:json_mode],
        vector_store: preset[:vector_store],
        embedding_base_url: preset[:embedding_base_url],
        embedding_model: preset[:embedding_model],
        embedding_dimensions: preset[:embedding_dimensions],
        label: title,
        applied_message: t("admin.ai_settings.provider_presets.applied_notice", name: title)
      }.compact
    end

    def active_llm_summary_label
      active = Setting.llm_provider.to_s.downcase == "anthropic" ? "anthropic" : "openai"
      if active == "anthropic"
        return t("admin.ai_settings.status.not_configured") unless Provider::Anthropic.configured?

        model = Setting.env_value("ANTHROPIC_MODEL").presence || Setting.anthropic_model.presence || Provider::Anthropic::DEFAULT_MODEL
        "Anthropic (#{model})"
      else
        return t("admin.ai_settings.status.not_configured") unless Provider::Openai.configured?

        base_url = Setting.env_value("OPENAI_URI_BASE").presence || Setting.openai_uri_base.presence
        model = Setting.env_value("OPENAI_MODEL").presence || Setting.openai_model.presence || "gpt-4.1"
        vendor = case base_url.to_s
        when /generativelanguage\.googleapis\.com/i then "Google Gemini"
        when /api\.x\.ai/i then "xAI Grok"
        when /openrouter\.ai/i then "OpenRouter"
        when /:20128|omniroute/i then "OmniRoute"
        when /localhost|127\.0\.0\.1|ollama/i then "Local / Ollama"
        when "" then "OpenAI"
        else "OpenAI-Compatible"
        end
        "#{vendor} (#{model})"
      end
    end

    def active_vector_store_label
      Setting.env_value("VECTOR_STORE_PROVIDER").presence ||
        Setting.vector_store_provider.presence ||
        t("admin.ai_settings.status.vector_auto")
    end

    def mcp_stdio_bridge_snippet(mcp_url)
      JSON.pretty_generate(
        mcpServers: {
          finance: {
            command: "npx",
            args: [ "-y", "mcp-remote", mcp_url ]
          }
        }
      )
    end

    def mcp_http_header_snippet(mcp_url)
      JSON.pretty_generate(
        mcpServers: {
          finance: {
            serverUrl: mcp_url,
            headers: {
              Authorization: "Bearer YOUR_MCP_API_TOKEN"
            }
          }
        }
      )
    end
  end
end
