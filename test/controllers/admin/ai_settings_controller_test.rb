# frozen_string_literal: true

require "test_helper"

class Admin::AiSettingsControllerTest < ActionDispatch::IntegrationTest
  RESET_SETTING_VARS = %w[
    llm_provider openai_access_token openai_uri_base openai_model openai_json_mode
    openai_supports_pdf_processing llm_context_window llm_max_response_tokens
    llm_max_items_per_call assistant_max_tool_call_iterations
    openai_request_timeout ai_response_timeout ai_health_probe_timeout
    anthropic_access_token anthropic_base_url anthropic_model
    vector_store_provider embedding_uri_base embedding_access_token
    embedding_model embedding_dimensions
    mcp_enabled mcp_oauth_registration_enabled mcp_api_token mcp_user_email api_enabled
    external_assistant_url external_assistant_token external_assistant_model
    external_assistant_agent_id external_assistant_allowed_emails
    ai_local_chat_first
  ].freeze

  setup do
    @super_admin = users(:sure_support_staff)
  end

  teardown do
    Setting.where(var: RESET_SETTING_VARS).delete_all
    Setting.clear_cache
  end

  test "requires authentication and super_admin role" do
    get admin_ai_settings_url
    assert_redirected_to new_session_path

    [ users(:family_member), users(:family_admin) ].each do |non_super_admin|
      sign_in non_super_admin

      Rails.configuration.stubs(:app_mode).returns("managed".inquiry)
      get admin_ai_settings_url
      assert_redirected_to root_path
      assert_equal I18n.t("admin.unauthorized"), flash[:alert]

      patch admin_ai_settings_url, params: { setting: { mcp_enabled: "0" } }
      assert_redirected_to root_path
      assert Setting.mcp_enabled?, "Non-super-admin must not disable MCP"
    end
  end

  test "super_admin can open all tabs in managed mode and self_hosted mode" do
    sign_in @super_admin

    [ "managed", "self_hosted" ].each do |mode|
      Rails.configuration.stubs(:app_mode).returns(mode.inquiry)
      ApplicationController.any_instance.stubs(:redis_connected?).returns(true)

      %w[providers mcp_api guides].each do |tab|
        get admin_ai_settings_url(tab: tab)
        assert_response :success, "Expected success for #{mode} tab=#{tab}"
        assert_no_match(/%\{[^}]+\}/, response.body, "Uninterpolated i18n placeholder leaked on #{tab}")
      end
    end

    get admin_ai_settings_url(tab: "providers")
    assert_select "[data-id='providers'] button[data-action='ai-provider-preset#apply'][data-provider='openai']", count: 6
    assert_select "[data-id='providers'] button[data-base-url='http://localhost:20128/v1'][data-model='auto']"
    assert_select "[data-id='providers'] button[data-action='ai-provider-preset#apply'][data-provider='anthropic']", count: 1
    assert_select "[data-id='providers'] button[data-embedding-model='gemini-embedding-001'][data-embedding-dimensions='3072']", count: 1
    assert_select "[data-id='providers'] button[data-provider='anthropic'][data-embedding-base-url]", count: 0

    get admin_ai_settings_url(tab: "guides")
    assert_select "[data-id='guides'] button[data-action='ai-provider-preset#apply'][data-provider='openai']", count: 6
    assert_select "[data-id='guides'] button[data-action='ai-provider-preset#apply'][data-provider='anthropic']", count: 1
    assert_includes response.body, "aistudio.google.com/apikey"
    assert_includes response.body, "antigravity"
    assert_includes response.body, "api.x.ai/v1"
    assert_includes response.body, "openrouter.ai"

    @super_admin.update!(locale: "pt-BR")
    get admin_ai_settings_url(tab: "guides")
    assert_response :success
    assert_no_match(/%\{[^}]+\}/, response.body)
    assert_includes response.body, "Hub de IA, MCP e API"
    assert_includes response.body, "Créditos Pré-Pagos do Google Antigravity"
  end

  test "super_admin can save Gemini, vector store, PDF toggle, and tool-iteration settings" do
    sign_in @super_admin
    Rails.configuration.stubs(:app_mode).returns("managed".inquiry)

    patch admin_ai_settings_url(tab: "providers"), params: {
      setting: {
        llm_provider: "openai",
        openai_access_token: "gem-test-key",
        openai_uri_base: "https://generativelanguage.googleapis.com/v1beta/openai",
        openai_model: "gemini-2.5-flash",
        openai_supports_pdf_processing: "0",
        llm_context_window: "100000",
        assistant_max_tool_call_iterations: "15",
        vector_store_provider: "pgvector",
        embedding_uri_base: "https://generativelanguage.googleapis.com/v1beta/openai",
        embedding_access_token: "emb-secret-key",
        embedding_model: "gemini-embedding-001",
        embedding_dimensions: "1024"
      }
    }

    assert_redirected_to admin_ai_settings_path(tab: "providers")
    Setting.clear_cache

    assert_equal "openai", Setting.llm_provider
    assert_equal "gem-test-key", Setting.openai_access_token
    assert_equal "https://generativelanguage.googleapis.com/v1beta/openai", Setting.openai_uri_base
    assert_equal "gemini-2.5-flash", Setting.openai_model
    assert_equal false, Setting.effective_openai_supports_pdf_processing?
    assert_equal 100_000, Setting.llm_context_window
    assert_equal 15, Setting.assistant_max_tool_call_iterations
    assert_equal "pgvector", Setting.vector_store_provider
    assert_equal "https://generativelanguage.googleapis.com/v1beta/openai", Setting.embedding_uri_base
    assert_equal "emb-secret-key", Setting.embedding_access_token
    assert_equal "gemini-embedding-001", Setting.embedding_model
    assert_equal 1024, Setting.embedding_dimensions
  end

  test "super_admin can save MCP and API governance settings and ENV takes precedence" do
    sign_in @super_admin

    patch admin_ai_settings_url(tab: "mcp_api"), params: {
      setting: {
        mcp_enabled: "0",
        mcp_oauth_registration_enabled: "0",
        api_enabled: "0",
        mcp_api_token: "static-db-token-123",
        mcp_user_email: "Admin@Example.com"
      }
    }

    assert_redirected_to admin_ai_settings_path(tab: "mcp_api")
    Setting.clear_cache

    assert_not Setting.mcp_enabled?
    assert_not Setting.mcp_oauth_registration_enabled?
    assert_not Setting.api_enabled?
    assert_equal "static-db-token-123", Setting.effective_mcp_api_token
    assert_equal "admin@example.com", Setting.effective_mcp_user_email

    with_env_overrides(
      "MCP_ENABLED" => "true",
      "API_ENABLED" => "true",
      "MCP_API_TOKEN" => "env-token-override",
      "MCP_USER_EMAIL" => "env@example.com"
    ) do
      assert Setting.mcp_enabled?
      assert Setting.api_enabled?
      assert_equal "env-token-override", Setting.effective_mcp_api_token
      assert_equal "env@example.com", Setting.effective_mcp_user_email
    end
  end

  test "returns 422 and preserves inputs when vector store or MCP validation fails" do
    sign_in @super_admin

    patch admin_ai_settings_url(tab: "providers"), params: {
      setting: {
        vector_store_provider: "invalid_backend",
        embedding_uri_base: "https://embeddings.example.com/v1"
      }
    }

    assert_response :unprocessable_entity
    assert_select "input[name='setting[embedding_uri_base]'][value='https://embeddings.example.com/v1']"

    patch admin_ai_settings_url(tab: "mcp_api"), params: {
      setting: {
        mcp_user_email: "not-an-email"
      }
    }

    assert_response :unprocessable_entity
    assert_select "input[name='setting[mcp_user_email]'][value='not-an-email']"
  end

  test "blocks SSRF metadata and private URLs in managed mode and rolls back partial writes on 422" do
    sign_in @super_admin
    Rails.configuration.stubs(:app_mode).returns("managed".inquiry)

    [
      "https://169.254.169.254/latest/meta-data",
      "https://metadata.google.internal/v1",
      "https://127.0.0.1:11434/v1",
      "http://ollama:11434/v1"
    ].each do |disallowed_url|
      patch admin_ai_settings_url(tab: "providers"), params: {
        setting: {
          openai_access_token: "should-not-persist",
          openai_uri_base: disallowed_url,
          openai_model: "qwen3:8b"
        }
      }

      assert_response :unprocessable_entity, "Expected #{disallowed_url} to be rejected"
      Setting.clear_cache
      assert_nil Setting.openai_access_token, "Partial write leaked when #{disallowed_url} failed validation"
    end
  end

  test "disconnect_external_assistant clears external credentials and resets assistant_type" do
    sign_in @super_admin
    @super_admin.family.update!(assistant_type: "external")
    Setting.external_assistant_url = "https://agent.example.com/v1/chat/completions"
    Setting.external_assistant_token = "agent-secret"
    Setting.external_assistant_model = "main"
    Setting.external_assistant_allowed_emails = "support@sure.am"

    delete disconnect_external_assistant_admin_ai_settings_url

    assert_redirected_to admin_ai_settings_path(tab: "providers")
    Setting.clear_cache
    assert_nil Setting.external_assistant_url
    assert_nil Setting.external_assistant_token
    assert_nil Setting.external_assistant_model
    assert_equal "builtin", @super_admin.family.reload.assistant_type
  end

  test "models returns the provider's list to super admins only" do
    catalog = mock(models: %w[model-a])
    Ai::ModelCatalog.expects(:new).once.returns(catalog)

    sign_in users(:sure_support_staff)
    get models_admin_ai_settings_url(provider: "openai")
    assert_equal %w[model-a], response.parsed_body["models"]

    sign_in users(:family_member)
    get models_admin_ai_settings_url(provider: "openai")
    assert_redirected_to root_url
  end

  test "explains in words where each provider sends data" do
    sign_in users(:sure_support_staff)
    get admin_ai_settings_url

    %w[local third_party depends].each do |destination|
      assert_includes response.body, I18n.t("admin.ai_settings.data_destination.#{destination}.label")
    end
    assert_select "[data-testid='ai-guide-omniroute']", text: /#{I18n.t("admin.ai_settings.data_destination.third_party.label")}/
  end

  test "hub provider forms save only edited values, so the model picker survives" do
    sign_in users(:sure_support_staff)
    get admin_ai_settings_url

    assert_select "[data-controller='ai-model-picker']", count: 2
    assert_select "form[data-auto-submit-form-trigger-event-value='change'] [data-controller='ai-model-picker']", count: 2
  end
end
