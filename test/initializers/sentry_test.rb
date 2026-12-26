require "test_helper"

class SentryTest < ActiveSupport::TestCase
  test "errors reported through Rails.error go to Sentry" do
    config = Sentry::Configuration.new
    Sentry.stubs(:init).yields(config)

    with_env_overrides("SENTRY_DSN" => "https://key@sentry.example/1") do
      load Rails.root.join("config/initializers/sentry.rb")
    end

    assert config.rails.register_error_subscriber
    assert_equal false, config.send_default_pii
    assert_equal false, config.enable_logs
  end
end

class SentryUserContextTest < ActionDispatch::IntegrationTest
  test "set_sentry_user attaches only pseudonymous user id" do
    admin = users(:family_admin)
    Sentry.expects(:set_user).with(id: admin.id).at_least_once

    with_env_overrides("SENTRY_DSN" => "https://key@sentry.example/1") do
      sign_in admin
      get root_path
    end
  end
end
