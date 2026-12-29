# frozen_string_literal: true

require "test_helper"

class Family::IrpfReportTest < ActionDispatch::IntegrationTest
  test "builds IRPF report scoped to accessible accounts and serves HTML and CSV" do
    admin = users(:family_admin)
    member = users(:family_member)
    family = admin.family

    pgbl_account = family.accounts.create!(
      owner: member,
      name: "Previdência Brasilprev PGBL",
      institution_name: "Banco do Brasil",
      balance: 18_000,
      currency: "BRL",
      subtype: "pgbl",
      accountable: Investment.new(subtype: "pgbl")
    )
    Balance.create!(account: pgbl_account, date: Date.new(2025, 12, 31), balance: 12_000, currency: "BRL")
    Balance.create!(account: pgbl_account, date: Date.new(2026, 12, 31), balance: 18_000, currency: "BRL")
    pgbl_account.entries.create!(
      date: Date.new(2026, 6, 15),
      amount: -6_000,
      name: "Aporte PGBL",
      currency: "BRL",
      entryable: Transaction.new(kind: "investment_contribution")
    )

    report = Family::IrpfReport.new(family, user: member, year: 2026)
    names = report.account_positions.map(&:name)
    assert_includes names, "Previdência Brasilprev PGBL"
    assert_not_includes names, accounts(:other_asset).name, "Private admin account must not leak into member IRPF report"

    pgbl_pos = report.account_positions.find { |p| p.account_id == pgbl_account.id }
    assert_equal 12_000.to_d, pgbl_pos.balance_prev_year
    assert_equal 18_000.to_d, pgbl_pos.balance_end_year
    assert_equal :tax_deferred, pgbl_pos.tax_treatment
    assert_equal 6_000.to_d, report.annual_totals.pgbl_contributions_total

    sign_in member
    get irpf_reports_path(year: 2026)
    assert_response :success
    assert_includes response.body, "Previdência Brasilprev PGBL"
    assert_not_includes response.body, accounts(:other_asset).name

    get irpf_reports_path(year: 2026, format: :csv)
    assert_response :success
    assert_equal "text/csv", response.media_type
    assert_includes response.body, "Previdência Brasilprev PGBL"
    assert_not_includes response.body, accounts(:other_asset).name
  end
end
