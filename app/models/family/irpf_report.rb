# frozen_string_literal: true

require "csv"

# Builds an annual calendar-year summary tailored for Brazilian Individual Income
# Tax (IRPF — Bens e Direitos, Posição em Custódia/Custo Médio, Rendimentos e
# Previdência PGBL/VGBL), strictly scoped to accounts accessible to `user`.
class Family::IrpfReport
  AccountPosition = Data.define(
    :account_id, :name, :institution, :account_type, :subtype_label,
    :tax_treatment, :currency, :balance_prev_year, :balance_end_year
  )

  HoldingPosition = Data.define(
    :ticker, :security_name, :account_name, :currency,
    :qty, :avg_cost, :total_cost, :market_value
  )

  AnnualTotals = Data.define(
    :income_total, :expenses_total, :dividends_total, :pgbl_contributions_total, :currency
  )

  attr_reader :family, :user, :year

  def initialize(family, user:, year: Date.current.year - 1)
    @family = family
    @user = user
    @year = year.to_i.clamp(1970, Date.current.year + 1)
  end

  def prev_year_date
    Date.new(year - 1, 12, 31)
  end

  def end_year_date
    Date.new(year, 12, 31)
  end

  def account_positions
    @account_positions ||= begin
      accounts = accessible_accounts.includes(:accountable).alphabetically.to_a
      prev_balances = balances_on_or_before(accounts.map(&:id), prev_year_date)
      end_balances = balances_on_or_before(accounts.map(&:id), end_year_date)

      accounts.map do |account|
        end_bal = end_balances[account.id]
        if end_bal.nil? && year >= Date.current.year
          end_bal = account.balance.to_d
        end

        AccountPosition.new(
          account_id: account.id,
          name: account.name,
          institution: account.institution_name.presence || "-",
          account_type: account.accountable_type,
          subtype_label: account.accountable.class.respond_to?(:long_subtype_label_for) ? (account.accountable.class.long_subtype_label_for(account.subtype) || account.accountable_type) : account.accountable_type,
          tax_treatment: account.tax_treatment || :taxable,
          currency: account.currency,
          balance_prev_year: (prev_balances[account.id] || 0).to_d,
          balance_end_year: (end_bal || 0).to_d
        )
      end
    end
  end

  def holding_positions
    @holding_positions ||= begin
      inv_ids = accessible_accounts.where(accountable_type: %w[Investment Crypto]).select(:id)
      latest_holdings = Holding::CurrentForInvestmentAccounts.new(inv_ids).relation.includes(:security, :account)

      latest_holdings.select { |h| h.qty.to_d.positive? }.sort_by { |h| [ h.account.name.to_s, h.security.ticker.to_s ] }.map do |holding|
        total_cost = holding.cost_basis&.to_d || (holding.avg_cost ? holding.qty.to_d * holding.avg_cost.to_d : holding.amount.to_d)
        unit_cost = holding.qty.to_d.positive? ? (total_cost / holding.qty.to_d) : 0.to_d

        HoldingPosition.new(
          ticker: holding.security.ticker,
          security_name: holding.security.name.presence || holding.security.ticker,
          account_name: holding.account.name,
          currency: holding.currency,
          qty: holding.qty.to_d,
          avg_cost: unit_cost.round(4),
          total_cost: total_cost.round(2),
          market_value: holding.amount.to_d.round(2)
        )
      end
    end
  end

  def annual_totals
    @annual_totals ||= begin
      date_range = Date.new(year, 1, 1)..end_year_date
      entries_scope = Entry
        .joins("INNER JOIN transactions ON transactions.id = entries.entryable_id AND entries.entryable_type = 'Transaction'")
        .where(account_id: accessible_accounts.select(:id), date: date_range, excluded: false)
        .where.not(transactions: { kind: %w[funds_movement cc_payment] })

      # In Finance's ledger convention, inflows/income are negative and outflows/expenses are positive.
      income = -entries_scope.where("entries.amount < 0").sum(:amount).to_d
      expenses = entries_scope.where("entries.amount > 0").sum(:amount).to_d
      dividends = -entries_scope
        .where("entries.amount < 0")
        .where("transactions.extra ->> 'investment_activity_label' IN ('dividend', 'interest')")
        .sum(:amount).to_d

      pgbl_account_ids = accessible_accounts
        .joins("INNER JOIN investments ON investments.id = accounts.accountable_id AND accounts.accountable_type = 'Investment'")
        .where("accounts.subtype = 'pgbl' OR investments.subtype = 'pgbl'")
        .select(:id)

      pgbl_contribs = Entry.where(account_id: pgbl_account_ids, date: date_range, excluded: false)
        .where("amount < 0")
        .sum(:amount).to_d.abs

      AnnualTotals.new(
        income_total: income.round(2),
        expenses_total: expenses.round(2),
        dividends_total: dividends.round(2),
        pgbl_contributions_total: pgbl_contribs.round(2),
        currency: family.currency
      )
    end
  end

  def to_csv
    CSV.generate(force_quotes: true) do |csv|
      csv << CsvSanitizer.sanitize_row([ "SECAO", "CONTA_OU_TICKER", "INSTITUICAO_OU_NOME", "TIPO_SUBTIPO", "TRATAMENTO_FISCAL", "MOEDA", "SITUACAO_31_12_#{year - 1}", "SITUACAO_31_12_#{year}", "QTD", "CUSTO_MEDIO" ])

      account_positions.each do |pos|
        csv << CsvSanitizer.sanitize_row([
          "BENS_E_DIREITOS_CONTA",
          pos.name,
          pos.institution,
          pos.subtype_label,
          pos.tax_treatment.to_s,
          pos.currency,
          format("%.2f", pos.balance_prev_year),
          format("%.2f", pos.balance_end_year),
          "",
          ""
        ])
      end

      holding_positions.each do |hold|
        csv << CsvSanitizer.sanitize_row([
          "CUSTODIA_CUSTO_AQUISICAO",
          hold.ticker,
          "#{hold.security_name} (#{hold.account_name})",
          "Holding",
          "taxable",
          hold.currency,
          "",
          format("%.2f", hold.total_cost),
          hold.qty.to_s("F"),
          format("%.4f", hold.avg_cost)
        ])
      end

      totals = annual_totals
      csv << CsvSanitizer.sanitize_row([ "RESUMO_ANUAL", "Entradas / Receitas", "", "", "", totals.currency, "", format("%.2f", totals.income_total), "", "" ])
      csv << CsvSanitizer.sanitize_row([ "RESUMO_ANUAL", "Dividendos e Juros", "", "", "", totals.currency, "", format("%.2f", totals.dividends_total), "", "" ])
      csv << CsvSanitizer.sanitize_row([ "RESUMO_ANUAL", "Aportes PGBL", "", "", "", totals.currency, "", format("%.2f", totals.pgbl_contributions_total), "", "" ])
      csv << CsvSanitizer.sanitize_row([ "RESUMO_ANUAL", "Saídas / Despesas", "", "", "", totals.currency, "", format("%.2f", totals.expenses_total), "", "" ])
    end
  end

  private
    def accessible_accounts
      user.accessible_accounts.visible.included_in_reports
    end

    def balances_on_or_before(account_ids, cutoff_date)
      return {} if account_ids.empty?

      Balance.where(account_id: account_ids)
        .where("date <= ?", cutoff_date)
        .select("DISTINCT ON (account_id) account_id, balance")
        .order(:account_id, date: :desc)
        .each_with_object({}) { |row, map| map[row.account_id] = row.balance }
    end
end
