# Public: the sign-in page, the PWA manifest and notifications show the icon
# before anyone is signed in. It serves only the installation's own icon.
class AppIconsController < ActionController::Base
  def show
    variant = AppIdentity::VARIANTS[params[:variant]]
    return head :not_found unless variant

    expires_in 1.hour, public: true

    if (png = AppIdentity.render_icon(params[:variant]))
      send_data png, type: "image/png", disposition: "inline"
    else
      send_file Rails.public_path.join(variant.default_file), type: "image/png", disposition: "inline"
    end
  end
end
