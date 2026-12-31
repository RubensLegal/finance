# frozen_string_literal: true

module Admin
  class AppIdentitiesController < Admin::BaseController
    def show
    end

    def update
      identity = params.require(:app_identity).permit(:name, :icon)
      AppIdentity.update!(name: identity[:name], icon: identity[:icon])
      redirect_to admin_app_identity_path, notice: t(".success")
    rescue AppIdentity::Error => e
      @name_input = identity[:name]
      flash.now[:alert] = t("admin.app_identities.errors.#{e.reason}")
      render :show, status: :unprocessable_entity
    end

    def destroy
      AppIdentity.reset!
      redirect_to admin_app_identity_path, notice: t(".success")
    end
  end
end
