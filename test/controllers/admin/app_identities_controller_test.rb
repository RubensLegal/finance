require "test_helper"

class Admin::AppIdentitiesControllerTest < ActionDispatch::IntegrationTest
  test "only super admins reach the screen" do
    [ users(:family_member), users(:family_admin) ].each do |user|
      sign_in user
      patch admin_app_identity_url, params: { app_identity: { name: "Nope" } }
      assert_redirected_to root_url
    end

    assert_not AppIdentity.customized?
  end

  test "a super admin renames the app and restores the default" do
    sign_in users(:sure_support_staff)

    get admin_app_identity_url
    assert_response :success

    patch admin_app_identity_url, params: { app_identity: { name: "Meu Caixa" } }
    assert_redirected_to admin_app_identity_url
    assert_equal "Meu Caixa", AppIdentity.name

    delete admin_app_identity_url
    assert_not AppIdentity.customized?
  end

  test "shows why input was refused" do
    sign_in users(:sure_support_staff)
    patch admin_app_identity_url, params: { app_identity: { name: "<x>" } }

    assert_response :unprocessable_entity
    assert_includes response.body, ERB::Util.html_escape(I18n.t("admin.app_identities.errors.invalid_name"))
  end

  test "the icon is public and defaults to the bundled file" do
    get "/app-icon/192.png"

    assert_response :success
    assert_equal "image/png", response.media_type

    get "/app-icon/999.png"
    assert_response :not_found
  end
end
