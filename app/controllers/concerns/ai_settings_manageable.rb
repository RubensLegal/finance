# frozen_string_literal: true

# Shared persistence, validation, and discovery logic for instance-wide AI,
# vector-store, MCP, and API configuration managed by Settings::HostingsController
# (self-hosted) and Admin::AiSettingsController (SaaS & self-hosted super admin).
module AiSettingsManageable
  extend ActiveSupport::Concern

  AI_SETTING_PERMITTED_KEYS = %i[
    openai_access_token
    openai_uri_base
    openai_model
    openai_json_mode
    openai_supports_pdf_processing
    anthropic_access_token
    anthropic_base_url
    anthropic_model
    jev_api_key
    jev_endpoint
    jev_model
    categorization_provider
    llm_provider
    llm_context_window
    llm_max_response_tokens
    llm_max_items_per_call
    assistant_max_tool_call_iterations
    openai_request_timeout
    ai_response_timeout
    ai_health_probe_timeout
    ai_local_chat_first
    external_assistant_url
    external_assistant_token
    external_assistant_model
    external_assistant_allowed_emails
    vector_store_provider
    embedding_uri_base
    embedding_access_token
    embedding_model
    embedding_dimensions
    ai_monthly_token_limit
    ai_monthly_cost_limit_usd
    mcp_enabled
    mcp_read_only
    mcp_oauth_registration_enabled
    mcp_api_token
    mcp_user_email
    api_enabled
  ].freeze

  VECTOR_STORE_PROVIDERS = %w[openai pgvector qdrant].freeze

  AI_NUMERIC_MINIMUMS = {
    llm_context_window: 256,
    llm_max_response_tokens: 64,
    llm_max_items_per_call: 1,
    openai_request_timeout: Provider::Openai::MIN_REQUEST_TIMEOUT,
    ai_response_timeout: Chat::MIN_RESPONSE_TIMEOUT.to_i,
    ai_health_probe_timeout: 1
  }.freeze

  AI_NUMERIC_RANGES = {
    assistant_max_tool_call_iterations: 1..25,
    embedding_dimensions: 1..16_384
  }.freeze

  private
    def apply_ai_settings!(submitted_params)
      reselect_external_agent = false

      Setting.transaction do
        if submitted_params.key?(:ai_local_chat_first)
          Setting.ai_local_chat_first = submitted_params[:ai_local_chat_first] == "1"
        end

        if submitted_params.key?(:openai_supports_pdf_processing) && !Setting.env_defined?("OPENAI_SUPPORTS_PDF_PROCESSING")
          Setting.openai_supports_pdf_processing = submitted_params[:openai_supports_pdf_processing] == "1"
        end

        update_encrypted_ai_setting(submitted_params, :openai_access_token)

        if submitted_params.key?(:openai_uri_base) && submitted_params[:openai_uri_base].present? && !Setting.env_present?("OPENAI_URI_BASE")
          validate_ai_endpoint_url!(
            submitted_params[:openai_uri_base],
            invalid_message: t("admin.ai_settings.update.invalid_openai_uri_base")
          )
        end

        if submitted_params.key?(:openai_uri_base) || submitted_params.key?(:openai_model)
          Setting.validate_openai_config!(
            uri_base: submitted_params[:openai_uri_base],
            model: submitted_params[:openai_model]
          )
        end

        Setting.openai_uri_base = submitted_params[:openai_uri_base] if submitted_params.key?(:openai_uri_base)
        Setting.openai_model = submitted_params[:openai_model] if submitted_params.key?(:openai_model)
        if submitted_params.key?(:openai_json_mode)
          Setting.openai_json_mode = submitted_params[:openai_json_mode].presence
        end

        update_encrypted_ai_setting(submitted_params, :anthropic_access_token)
        update_anthropic_endpoint_settings!(submitted_params)

        if submitted_params.key?(:llm_provider)
          provider = submitted_params[:llm_provider].to_s
          Setting.llm_provider = provider if %w[openai anthropic].include?(provider)
        end

        update_encrypted_ai_setting(submitted_params, :jev_api_key)
        update_jev_endpoint_settings!(submitted_params)

        AI_NUMERIC_MINIMUMS.each do |key, minimum|
          next unless submitted_params.key?(key)

          raw = submitted_params[key].to_s.strip
          if raw.blank?
            Setting.public_send(:"#{key}=", nil)
            next
          end
          parsed = Integer(raw, 10) rescue nil
          if parsed.nil? || parsed < minimum
            scope = key == :llm_max_items_per_call ? "llm_provider_selector" : "openai_settings"
            label = t("settings.hostings.#{scope}.#{key.to_s.delete_prefix("llm_")}_label")
            raise Setting::ValidationError, t("settings.hostings.update.invalid_llm_budget", field: label, minimum: minimum)
          end
          Setting.public_send(:"#{key}=", parsed)
        end

        AI_NUMERIC_RANGES.each do |key, range|
          next unless submitted_params.key?(key)

          raw = submitted_params[key].to_s.strip
          if raw.blank?
            Setting.public_send(:"#{key}=", nil)
            next
          end
          parsed = Integer(raw, 10) rescue nil
          if parsed.nil? || !range.cover?(parsed)
            raise Setting::ValidationError, t("admin.ai_settings.update.invalid_range", field: key.to_s.humanize, minimum: range.min, maximum: range.max)
          end
          Setting.public_send(:"#{key}=", parsed)
        end

        update_vector_store_and_embedding_settings!(submitted_params)
        update_mcp_and_api_governance_settings!(submitted_params)

        reselect_external_agent = update_external_assistant_settings!(submitted_params)
        if submitted_params.key?(:external_assistant_allowed_emails) && !Setting.env_present?("EXTERNAL_ASSISTANT_ALLOWED_EMAILS")
          Setting.external_assistant_allowed_emails = submitted_params[:external_assistant_allowed_emails].to_s.strip.presence
        end

        update_assistant_type
        update_categorization_provider(submitted_params)
        update_categorization_tuning
      end

      reselect_external_agent
    end

    def validate_ai_endpoint_url!(raw_url, invalid_message:)
      reason = Ai::EndpointUrlValidator.reason(raw_url)
      return if reason.nil?

      case reason
      when :https_required
        raise Setting::ValidationError, t("admin.ai_settings.update.https_required_in_managed_mode")
      when :disallowed_address
        raise Setting::ValidationError, t("admin.ai_settings.update.disallowed_endpoint_address")
      else
        raise Setting::ValidationError, invalid_message
      end
    end

    def update_anthropic_endpoint_settings!(submitted_params)
      if submitted_params.key?(:anthropic_base_url)
        raw_base_url = submitted_params[:anthropic_base_url].to_s.strip
        if raw_base_url.blank?
          Setting.anthropic_base_url = nil
        else
          validate_ai_endpoint_url!(raw_base_url, invalid_message: t("settings.hostings.update.invalid_anthropic_base_url"))

          effective_model =
            if submitted_params.key?(:anthropic_model)
              submitted_params[:anthropic_model].to_s.strip
            else
              Setting.anthropic_model.to_s.strip
            end
          if effective_model.blank?
            raise Setting::ValidationError, t("settings.hostings.update.anthropic_model_required_for_base_url")
          end

          Setting.anthropic_base_url = raw_base_url
        end
      end

      if submitted_params.key?(:anthropic_model)
        Setting.anthropic_model = submitted_params[:anthropic_model].presence
      end
    end

    def update_jev_endpoint_settings!(submitted_params)
      if submitted_params.key?(:jev_endpoint)
        raw_endpoint = submitted_params[:jev_endpoint].to_s.strip
        stored_endpoint = Setting.jev_endpoint
        if stored_endpoint.present? && raw_endpoint == Ai::Instrumentation::Redactor.url(stored_endpoint)
          # Redacted echo on blur; preserve stored value.
        elsif raw_endpoint.blank?
          Setting.jev_endpoint = nil
        else
          unless Ai::LegacyEnvConfig::Jev.endpoint_allowed?(raw_endpoint)
            raise Setting::ValidationError, t("settings.hostings.update.invalid_jev_endpoint")
          end
          if Ai::LegacyEnvConfig::Jev.unsupported_reason(raw_endpoint)
            raise Setting::ValidationError, t("settings.hostings.update.unsupported_jev_endpoint")
          end

          Setting.jev_endpoint = raw_endpoint
        end
      end

      if submitted_params.key?(:jev_model)
        Setting.jev_model = submitted_params[:jev_model].presence
      end
    end

    def update_vector_store_and_embedding_settings!(submitted_params)
      if submitted_params.key?(:vector_store_provider) && !Setting.env_present?("VECTOR_STORE_PROVIDER")
        provider = submitted_params[:vector_store_provider].to_s.strip.presence
        if provider && !VECTOR_STORE_PROVIDERS.include?(provider)
          raise Setting::ValidationError, t("admin.ai_settings.update.invalid_vector_store_provider")
        end

        Setting.vector_store_provider = provider
      end

      if submitted_params.key?(:embedding_uri_base) && !Setting.env_present?("EMBEDDING_URI_BASE")
        raw_url = submitted_params[:embedding_uri_base].to_s.strip
        if raw_url.blank?
          Setting.embedding_uri_base = nil
        else
          validate_ai_endpoint_url!(raw_url, invalid_message: t("admin.ai_settings.update.invalid_embedding_uri_base"))

          Setting.embedding_uri_base = raw_url
        end
      end

      update_encrypted_ai_setting(submitted_params, :embedding_access_token) unless Setting.env_present?("EMBEDDING_ACCESS_TOKEN")

      if submitted_params.key?(:embedding_model) && !Setting.env_present?("EMBEDDING_MODEL")
        Setting.embedding_model = submitted_params[:embedding_model].to_s.strip.presence
      end
    end

    def update_mcp_and_api_governance_settings!(submitted_params)
      if submitted_params.key?(:mcp_enabled) && !Setting.env_present?("MCP_ENABLED")
        Setting.mcp_enabled = submitted_params[:mcp_enabled] == "1"
      end

      if submitted_params.key?(:mcp_read_only) && !Setting.env_present?("MCP_READ_ONLY")
        Setting.mcp_read_only = submitted_params[:mcp_read_only] == "1"
      end

      if submitted_params.key?(:mcp_oauth_registration_enabled) && !Setting.env_present?("MCP_OAUTH_REGISTRATION_ENABLED")
        Setting.mcp_oauth_registration_enabled = submitted_params[:mcp_oauth_registration_enabled] == "1"
      end

      if submitted_params.key?(:api_enabled) && !Setting.env_present?("API_ENABLED")
        Setting.api_enabled = submitted_params[:api_enabled] == "1"
      end

      update_encrypted_ai_setting(submitted_params, :mcp_api_token) unless Setting.env_present?("MCP_API_TOKEN")

      if submitted_params.key?(:mcp_user_email) && !Setting.env_present?("MCP_USER_EMAIL")
        email = submitted_params[:mcp_user_email].to_s.strip.downcase.presence
        if email.present? && !email.match?(URI::MailTo::EMAIL_REGEXP)
          raise Setting::ValidationError, t("admin.ai_settings.update.invalid_mcp_user_email")
        end

        Setting.mcp_user_email = email
      end

      if submitted_params.key?(:ai_monthly_token_limit) && !Setting.env_present?("AI_MONTHLY_TOKEN_LIMIT")
        raw_tokens = submitted_params[:ai_monthly_token_limit].to_s.strip
        if raw_tokens.blank?
          Setting.ai_monthly_token_limit = nil
        else
          parsed_tokens = Integer(raw_tokens, 10, exception: false)
          if parsed_tokens.nil? || parsed_tokens < 1_000
            raise Setting::ValidationError, t("settings.hostings.update.invalid_llm_budget", field: t("admin.ai_settings.mcp_api_settings.quotas.token_limit_label"), minimum: 1_000)
          end
          Setting.ai_monthly_token_limit = parsed_tokens
        end
      end

      if submitted_params.key?(:ai_monthly_cost_limit_usd) && !Setting.env_present?("AI_MONTHLY_COST_LIMIT_USD")
        raw_cost = submitted_params[:ai_monthly_cost_limit_usd].to_s.strip
        if raw_cost.blank?
          Setting.ai_monthly_cost_limit_usd = nil
        else
          parsed_cost = BigDecimal(raw_cost) rescue nil
          if parsed_cost.nil? || parsed_cost <= 0
            raise Setting::ValidationError, t("admin.ai_settings.update.invalid_monthly_cost_limit")
          end
          Setting.ai_monthly_cost_limit_usd = format("%.2f", parsed_cost)
        end
      end
    end

    def load_external_assistant_models
      @external_assistant_models = []
      @external_assistant_catalog_error = nil
      return unless Current.family.effective_assistant_type == "external"

      config = Assistant::External.config
      return unless config.url.present? && config.token.present?

      @external_assistant_models = Assistant::External::ModelCatalog.new(
        url: config.url,
        token: config.token,
        open_timeout: 3,
        read_timeout: 5
      ).models
    rescue Assistant::External::ModelCatalog::Error => error
      @external_assistant_catalog_error = error.message
    end

    def update_external_assistant_settings!(submitted_params)
      keys = %i[external_assistant_url external_assistant_token external_assistant_model]
      return false unless keys.any? { |key| submitted_params.key?(key) }

      if submitted_params.key?(:external_assistant_url) && submitted_params[:external_assistant_url].present? && !Setting.env_present?("EXTERNAL_ASSISTANT_URL")
        validate_ai_endpoint_url!(
          submitted_params[:external_assistant_url],
          invalid_message: t("admin.ai_settings.update.invalid_external_assistant_url")
        )
      end

      current = Assistant::External.config
      url = Setting.env_value("EXTERNAL_ASSISTANT_URL") || submitted_external_assistant_url(submitted_params, current.url)
      token = Setting.env_value("EXTERNAL_ASSISTANT_TOKEN") || submitted_external_assistant_token(submitted_params, current.token)
      connection_changed = url != current.url || token != current.token

      model_submitted = submitted_params.key?(:external_assistant_model)
      model = model_submitted ? submitted_params[:external_assistant_model].presence : Setting.external_assistant_model.presence
      raise Setting::ValidationError, t("settings.hostings.assistant_settings.external_agent_required") if model_submitted && model.blank?

      reselect = false
      if model_submitted
        unless external_assistant_model_ids(url, token).include?(model)
          raise Setting::ValidationError, t("settings.hostings.assistant_settings.external_agent_invalid") unless connection_changed

          model = nil
          reselect = true
        end
      elsif connection_changed && model.present? && !Setting.env_present?("EXTERNAL_ASSISTANT_MODEL")
        available = begin
          external_assistant_model_ids(url, token)
        rescue Setting::ValidationError
          []
        end
        unless available.include?(model)
          model = nil
          reselect = true
        end
      end

      Setting.transaction do
        Setting.external_assistant_url = submitted_params[:external_assistant_url] if submitted_params.key?(:external_assistant_url)
        update_encrypted_ai_setting(submitted_params, :external_assistant_token)
        if model_submitted || reselect
          Setting.external_assistant_model = model
          Setting.external_assistant_agent_id = nil
        end
      end

      reselect
    end

    def submitted_external_assistant_url(submitted_params, current_url)
      return current_url unless submitted_params.key?(:external_assistant_url)

      submitted_params[:external_assistant_url].presence
    end

    def submitted_external_assistant_token(submitted_params, current_token)
      return current_token unless submitted_params.key?(:external_assistant_token)

      value = submitted_params[:external_assistant_token].to_s.strip
      value == "********" ? current_token : value.presence
    end

    def external_assistant_model_ids(url, token)
      Assistant::External::ModelCatalog.new(url: url, token: token).models.pluck(:id)
    rescue Assistant::External::ModelCatalog::Error => error
      raise Setting::ValidationError, t("settings.hostings.assistant_settings.agent_discovery_error", error: error.message)
    end

    def update_categorization_provider(submitted_params)
      return unless submitted_params.key?(:categorization_provider)
      return if Setting.env_present?("CATEGORIZATION_PROVIDER")
      return unless preview_features_enabled?

      provider = submitted_params[:categorization_provider].to_s
      return unless Ai::LegacyEnvConfig::CATEGORIZATION_PROVIDERS.include?(provider)

      Setting.categorization_provider = provider
    end

    def update_categorization_tuning
      return unless params[:family].present?
      return unless preview_features_enabled?

      updates = {}

      if params[:family][:categorization_confidence_threshold].present? && !Setting.env_present?("CATEGORIZATION_CONFIDENCE_THRESHOLD")
        updates[:categorization_confidence_threshold] = unit_interval!(
          params[:family][:categorization_confidence_threshold],
          t("settings.hostings.categorization_provider_selector.confidence_threshold_label")
        )
      end

      if params[:family][:categorization_shadow_rate].present? && !Setting.env_present?("CATEGORIZATION_SHADOW_RATE")
        updates[:categorization_shadow_rate] = unit_interval!(
          params[:family][:categorization_shadow_rate],
          t("settings.hostings.categorization_provider_selector.shadow_rate_label")
        )
      end

      Current.family.update!(updates) if updates.any?
    end

    def unit_interval!(raw, field_label)
      value = Float(raw.to_s.strip) rescue nil

      if value.nil? || value.negative? || value > 1
        raise Setting::ValidationError,
              t("settings.hostings.update.invalid_categorization_rate", field: field_label)
      end

      value
    end

    def update_assistant_type
      return unless params[:family].present? && params[:family][:assistant_type].present?
      return if Setting.env_present?("ASSISTANT_TYPE")

      assistant_type = params[:family][:assistant_type]
      Current.family.update!(assistant_type: assistant_type) if Family::ASSISTANT_TYPES.include?(assistant_type)
    end

    def disconnect_external_assistant_settings!
      Setting.external_assistant_url = nil
      Setting.external_assistant_token = nil
      Setting.external_assistant_model = nil
      Setting.external_assistant_agent_id = nil
      Current.family.update!(assistant_type: "builtin") unless Setting.env_present?("ASSISTANT_TYPE")
    end

    def assign_preserved_ai_inputs(submitted_params)
      @openai_uri_base_input = submitted_params[:openai_uri_base] if submitted_params.key?(:openai_uri_base)
      @openai_model_input = submitted_params[:openai_model] if submitted_params.key?(:openai_model)
      @anthropic_base_url_input = submitted_params[:anthropic_base_url] if submitted_params.key?(:anthropic_base_url)
      @anthropic_model_input = submitted_params[:anthropic_model] if submitted_params.key?(:anthropic_model)
      @jev_endpoint_input = submitted_params[:jev_endpoint] if submitted_params.key?(:jev_endpoint)
      @jev_model_input = submitted_params[:jev_model] if submitted_params.key?(:jev_model)
      @embedding_uri_base_input = submitted_params[:embedding_uri_base] if submitted_params.key?(:embedding_uri_base)
      @embedding_model_input = submitted_params[:embedding_model] if submitted_params.key?(:embedding_model)
      @mcp_user_email_input = submitted_params[:mcp_user_email] if submitted_params.key?(:mcp_user_email)
    end

    def update_encrypted_ai_setting(submitted_params, param_key)
      return unless submitted_params.key?(param_key)

      value = submitted_params[param_key].to_s.strip
      return if value == "********"

      Setting.public_send(:"#{param_key}=", value.presence)
    end
end
