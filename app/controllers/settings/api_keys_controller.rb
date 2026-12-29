# frozen_string_literal: true

class Settings::ApiKeysController < ApplicationController
  EXPIRATION_OPTIONS_DAYS = [ 30, 90, 365 ].freeze

  layout "settings"

  before_action :set_api_key, only: [ :show, :destroy ]

  def index
    @api_keys = Current.user.api_keys.active.visible.order(created_at: :desc)
    @breadcrumbs = [
      [ t("breadcrumbs.home"), root_path ],
      [ t("breadcrumbs.api_keys"), nil ]
    ]
  end

  def show
    @newly_created = params[:newly_created].present?
    @breadcrumbs = [
      [ t("breadcrumbs.home"), root_path ],
      [ t("breadcrumbs.api_keys"), settings_api_keys_path ],
      [ @api_key.name, nil ]
    ]
  end

  def new
    @api_key = ApiKey.new
  end

  def create
    if Current.user.guest? && Array(api_key_params[:scopes]).include?("read_write")
      respond_to do |format|
        format.html { redirect_to settings_api_keys_path, alert: t("shared.require_non_guest") }
        format.turbo_stream { head :forbidden }
        format.json { head :forbidden }
      end
      return
    end

    @plain_key = ApiKey.generate_secure_key
    @api_key = Current.user.api_keys.build(api_key_params)
    @api_key.expires_at = resolved_expiration_time
    @api_key.key = @plain_key

    # audit_log_failed distinguishes "the key itself is invalid" (@api_key
    # carries real validation errors, :new renders them) from "the audit
    # write failed" (the transaction rolls back @api_key to a fresh record
    # with no errors of its own — rendering :new for that case alone would be
    # a 422 with nothing on it explaining what happened).
    audit_log_failed = false

    ActiveRecord::Base.transaction do
      @api_key.save!

      begin
        SecurityAuditLog.log_api_key_created!(user: Current.user, api_key: @api_key, request: request, actor: Current.true_user)
      rescue ActiveRecord::ActiveRecordError => e
        Rails.logger.error("[Settings::ApiKeys] Failed to write audit log for created key: #{e.message}")
        audit_log_failed = true
        raise ActiveRecord::Rollback
      end
    end

    if audit_log_failed
      flash.now[:alert] = t(".creation_failed")
      render :new, status: :unprocessable_entity
    else
      flash[:notice] = t(".success")
      redirect_to settings_api_key_path(@api_key, newly_created: true)
    end
  rescue ActiveRecord::RecordInvalid
    render :new, status: :unprocessable_entity
  end

  def destroy
    begin
      @api_key.revoke!
    rescue ActiveRecord::RecordInvalid, ActiveRecord::RecordNotDestroyed
      flash[:alert] = t(".revoke_failed")
      return redirect_to settings_api_keys_path
    end

    begin
      SecurityAuditLog.log_api_key_revoked!(user: Current.user, api_key: @api_key, request: request, actor: Current.true_user)
    rescue ActiveRecord::ActiveRecordError => e
      Rails.logger.error("[Settings::ApiKeys] Failed to write audit log for revoked key #{@api_key.id}: #{e.message}")
    end

    flash[:notice] = t(".revoked_successfully")
    redirect_to settings_api_keys_path
  end

  private

    # `.visible` excludes the demo monitoring key, so a demo key id 404s here
    # before #destroy can revoke it — this is intentional (see the SECURITY note
    # on ApiKey's `visible` scope).
    def set_api_key
      @api_key = Current.user.api_keys.active.visible.find(params[:id])
    end

    def api_key_params
      permitted_params = params.require(:api_key).permit(:name, :scopes)
      if permitted_params[:scopes].present?
        permitted_params[:scopes] = [ permitted_params[:scopes] ]
      end
      permitted_params
    end

    def resolved_expiration_time
      raw_days = params.dig(:api_key, :expires_in_days).to_s.strip
      return nil if raw_days.blank?

      days = Integer(raw_days, 10, exception: false)
      days.days.from_now if days && EXPIRATION_OPTIONS_DAYS.include?(days)
    end
end
