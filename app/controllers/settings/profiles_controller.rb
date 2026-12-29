class Settings::ProfilesController < ApplicationController
  layout :layout_for_settings_profile

  def show
    @user = Current.user
    @users = Current.family.users.order(:created_at)
    @pending_invitations = Current.family.invitations.pending
    @breadcrumbs = [
      [ t("breadcrumbs.home"), root_path ],
      [ t("breadcrumbs.profile"), nil ]
    ]
  end

  def destroy
    unless Current.user.admin?
      flash[:alert] = t("settings.profiles.destroy.not_authorized")
      redirect_to settings_profile_path
      return
    end

    @user = Current.family.users.find(params[:user_id])

    if @user == Current.user
      flash[:alert] = t("settings.profiles.destroy.cannot_remove_self")
      redirect_to settings_profile_path
      return
    end

    if @user.super_admin? && !Current.user.super_admin?
      flash[:alert] = t("settings.profiles.destroy.not_authorized")
      redirect_to settings_profile_path
      return
    end

    if @user.owned_accounts.where.not(family_id: Current.family.id).exists?
      flash[:alert] = t(".member_owns_other_family_data")
      redirect_to settings_profile_path
      return
    end

    if @user.remove_from_family!
      # Also destroy the invitation associated with this user for this family
      Current.family.invitations.find_by(email: @user.email)&.destroy
      flash[:notice] = t(".member_removed")
    else
      flash[:alert] = t(".member_removal_failed")
    end

    redirect_to settings_profile_path
  end

  def promote_admin
    unless Current.user.admin?
      redirect_to settings_profile_path, alert: t("settings.profiles.destroy.not_authorized")
      return
    end

    member = Current.family.users.find(params[:user_id])
    if member.role == "member" && member.update(role: "admin")
      redirect_to settings_profile_path, notice: t(".promoted", name: member.display_name)
    else
      redirect_to settings_profile_path, alert: t(".promote_failed")
    end
  end

  def export_personal_data
    personal_json = JSON.pretty_generate(
      exported_at: Time.current.iso8601,
      user: {
        id: Current.user.id,
        email: Current.user.email,
        first_name: Current.user.first_name,
        last_name: Current.user.last_name,
        role: Current.user.role,
        locale: Current.user.locale,
        ai_enabled: Current.user.ai_enabled?,
        ai_consent_accepted_at: Current.user.preferences&.dig("ai_consent_accepted_at"),
        created_at: Current.user.created_at&.iso8601
      },
      family: {
        id: Current.family.id,
        name: Current.family.name,
        currency: Current.family.currency,
        timezone: Current.family.timezone
      }
    )

    exporter = Family::DataExporter.new(Current.family, user: Current.user)
    exporter.generate_export_file(extra_entries: { "personal_profile.json" => personal_json }) do |zip_file|
      send_data zip_file.read,
        filename: "finance_personal_export_#{Time.current.strftime('%Y%m%d_%H%M%S')}.zip",
        type: "application/zip",
        disposition: "attachment"
    end
  end

  private

    def layout_for_settings_profile
      Current.user&.ui_layout_intro? ? "application" : "settings"
    end
end
