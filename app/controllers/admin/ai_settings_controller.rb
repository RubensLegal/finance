# frozen_string_literal: true

module Admin
  class AiSettingsController < Admin::BaseController
    include AiSettingsManageable

    helper Settings::HostingsHelper

    def show
      load_page_state
      load_external_assistant_models
    end

    def update
      reselect_external_agent = apply_ai_settings!(ai_settings_params)

      if reselect_external_agent
        redirect_to admin_ai_settings_path(tab: target_tab),
                    alert: t("settings.hostings.assistant_settings.external_agent_reselect")
      else
        redirect_to admin_ai_settings_path(tab: target_tab),
                    notice: t("settings.hostings.update.success")
      end
    rescue Setting::ValidationError => error
      Setting.clear_cache
      assign_preserved_ai_inputs(ai_settings_params)
      flash.now[:alert] = error.message
      load_page_state
      load_external_assistant_models
      render :show, status: :unprocessable_entity
    end

    def models
      endpoint = Ai::LegacyEnvConfig.catalog_endpoint(params[:provider])
      return head :bad_request unless endpoint

      render json: { models: Ai::ModelCatalog.new(endpoint).models }
    rescue Ai::ModelCatalog::Error => e
      render json: { error: t("admin.ai_settings.model_picker.errors.#{e.reason}") }, status: :unprocessable_entity
    end

    def disconnect_external_assistant
      disconnect_external_assistant_settings!
      redirect_to admin_ai_settings_path(tab: "providers"),
                  notice: t("settings.hostings.disconnect_external_assistant.external_assistant_disconnected")
    rescue => e
      Rails.logger.error("[External Assistant] Disconnect failed: #{e.message}")
      redirect_to admin_ai_settings_path(tab: "providers"), alert: t("settings.hostings.update.failure")
    end

    private
      def load_page_state
        @breadcrumbs = [
          [ t("breadcrumbs.home"), root_path ],
          [ t("breadcrumbs.ai_settings"), nil ]
        ]
        @active_tab = target_tab
        @mcp_url = "#{request.base_url}/mcp"
        @api_base_url = "#{request.base_url}/api/v1"
        @oauth_discovery_url = "#{request.base_url}/.well-known/oauth-authorization-server"
        @oauth_registration_url = "#{request.base_url}/register"
      end

      def target_tab
        params[:tab].presence_in(%w[providers mcp_api guides]) || "providers"
      end

      def ai_settings_params
        return ActionController::Parameters.new unless params.key?(:setting)

        params.require(:setting).permit(*AI_SETTING_PERMITTED_KEYS)
      end
  end
end
