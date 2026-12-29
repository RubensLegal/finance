# frozen_string_literal: true

require "test_helper"

class AiGovernancePackTest < ActiveSupport::TestCase
  setup do
    @admin = users(:family_admin)
    @family = @admin.family
  end

  teardown do
    Setting.where(var: %w[ai_monthly_token_limit ai_monthly_cost_limit_usd]).delete_all
    Setting.clear_cache
  end

  test "enabling ai_enabled stamps LGPD consent timestamp and version on user preferences" do
    @admin.update!(ai_enabled: false)
    freeze_time do
      @admin.update!(ai_enabled: true)
      assert_equal Time.current.iso8601, @admin.preferences["ai_consent_accepted_at"]
      assert_equal "lgpd-v1", @admin.preferences["ai_consent_version"]
      assert_equal Time.current.to_i, @admin.ai_consent_accepted_at.to_i
    end
  end

  test "monthly AI token and cost limits gate Ai::Consent when exceeded" do
    assert_nil Ai::Consent.denial(:chat, family: @family, user: @admin)

    Setting.ai_monthly_token_limit = 5_000
    Setting.clear_cache
    @family.llm_usages.create!(
      provider: "openai",
      model: "gpt-4.1",
      operation: "chat",
      prompt_tokens: 4_000,
      completion_tokens: 1_500,
      total_tokens: 5_500,
      estimated_cost: 0.05
    )

    assert_equal :monthly_quota_exceeded, Ai::Consent.denial(:chat, family: @family, user: @admin)
  end

  test "exclude_from_ai hides confidential accounts from AI tools and auto-categorizer" do
    vault_account = @family.accounts.create!(
      owner: @admin,
      name: "Vault Secret Account",
      balance: 99_000,
      currency: "USD",
      exclude_from_ai: true,
      accountable: Depository.new
    )
    entry = vault_account.entries.create!(
      date: Date.current,
      amount: 42,
      name: "Confidential Purchase",
      currency: "USD",
      entryable: Transaction.new
    )

    accounts_result = Assistant::Function::GetAccounts.new(@admin).call
    listed_names = accounts_result[:accounts].map { |a| a[:name] }
    assert_not_includes listed_names, "Vault Secret Account"

    txns_result = Assistant::Function::GetTransactions.new(@admin).call
    txn_ids = txns_result[:transactions].map { |t| t[:id] }
    assert_not_includes txn_ids, entry.transaction.id
  end

  test "member can download LGPD personal data export and admin removal promotes remaining member" do
    member = users(:family_member)
    exporter = Family::DataExporter.new(@family, user: member)

    exporter.generate_export_file(extra_entries: { "personal_profile.json" => '{"ok":true}' }) do |zip_file|
      Zip::File.open_buffer(zip_file) do |zip|
        assert_not_nil zip.find_entry("personal_profile.json")
        accounts_csv = zip.read("accounts.csv")
        assert_not_includes accounts_csv, accounts(:other_asset).name
      end
    end

    # When the sole admin leaves a family that still has an active member, that member becomes admin
    isolated_family = Family.create!(name: "Succession Household", currency: "BRL")
    sole_admin = isolated_family.users.create!(
      first_name: "Sole", last_name: "Admin", email: "sole-admin@example.com",
      password: "Maybetestpassword817983172!", role: "admin", onboarded_at: Time.current
    )
    remaining_member = isolated_family.users.create!(
      first_name: "Next", last_name: "Admin", email: "next-admin@example.com",
      password: "Maybetestpassword817983172!", role: "member", onboarded_at: Time.current
    )

    assert sole_admin.remove_from_family!
    assert_equal "admin", remaining_member.reload.role
  end
end
