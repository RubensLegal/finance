require "test_helper"

class DebugLogEntryTest < ActiveSupport::TestCase
  test "capture infers provider key and family from account" do
    entry = DebugLogEntry.capture(
      category: "provider_sync",
      level: "warn",
      message: "Provider event",
      source: "Provider::Test",
      account: accounts(:depository),
      provider: :twelve_data,
      metadata: { test: true }
    )

    assert entry.persisted?
    assert_equal "twelve_data", entry.provider_key
    assert_equal accounts(:depository), entry.account
    assert_equal accounts(:depository).family, entry.family
  end

  test "capture redacts sensitive metadata keys recursively" do
    entry = DebugLogEntry.capture(
      category: "provider_sync",
      level: "warn",
      message: "Sanitized event",
      source: "Provider::Test",
      metadata: {
        api_key: "secret-key",
        max_tokens: 200,
        nested: {
          email: "person@example.com",
          password: "pw",
          access_token: "tok",
          safe_code: "OK"
        }
      }
    )

    assert_equal "[REDACTED]", entry.metadata["api_key"]
    assert_equal 200, entry.metadata["max_tokens"]
    assert_equal "[REDACTED]", entry.metadata.dig("nested", "email")
    assert_equal "[REDACTED]", entry.metadata.dig("nested", "password")
    assert_equal "[REDACTED]", entry.metadata.dig("nested", "access_token")
    assert_equal "OK", entry.metadata.dig("nested", "safe_code")
  end
end
