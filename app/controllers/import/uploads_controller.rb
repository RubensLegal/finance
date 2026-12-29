class Import::UploadsController < ApplicationController
  include ViewableImports
  include ImportGuestGuardable

  layout "imports"

  before_action :set_import
  before_action :require_import_editable!, only: :update

  def show
  end

  def sample_csv
    template = @import.csv_template if @import.respond_to?(:csv_template)

    unless template
      redirect_to import_upload_path(@import), alert: t("import.uploads.sample_csv.unavailable", default: "A sample CSV is not available for this import type.")
      return
    end

    send_data template.to_csv,
      filename: "#{@import.type.underscore.split('_').first}_sample.csv",
      type: "text/csv",
      disposition: "attachment"
  end

  def update
    if @import.is_a?(QifImport)
      handle_qif_upload
    elsif @import.is_a?(SureImport)
      update_sure_import_upload
    elsif @import.is_a?(MonarchImport)
      update_monarch_import_upload
    elsif @import.is_a?(TransactionImport) && OfxParser.valid?(csv_str)
      handle_ofx_upload
    elsif csv_valid?(csv_str)
      @import.account = import_account_id.present? ? accessible_accounts.find(import_account_id) : nil
      @import.assign_attributes(raw_file_str: csv_str, col_sep: upload_params[:col_sep])
      @import.preset_for_uploaded_csv
      @import.save!(validate: false)

      redirect_to import_configuration_path(@import, template_hint: true), notice: t("imports.create.csv_uploaded")
    else
      flash.now[:alert] = t("import.uploads.show.csv_invalid", default: "Must be valid CSV with headers and at least one row of data")

      render :show, status: :unprocessable_entity
    end
  end

  private

    def update_sure_import_upload
      uploaded = upload_params[:ndjson_file]
      unless uploaded.present?
        flash.now[:alert] = t("import.uploads.sure_import.ndjson_invalid", default: "Must be valid NDJSON with at least one record")
        render :show, status: :unprocessable_entity
        return
      end

      if uploaded.size > SureImport.max_ndjson_size
        flash.now[:alert] = t("imports.create.file_too_large", max_size: SureImport.max_ndjson_size / 1.megabyte)
        render :show, status: :unprocessable_entity
        return
      end

      content = uploaded.read
      uploaded.rewind

      if ndjson_valid?(content)
        uploaded.rewind
        @import.ndjson_file.attach(uploaded)
        @import.sync_ndjson_rows_count!
        redirect_to import_path(@import), notice: t("imports.create.ndjson_uploaded")
      else
        flash.now[:alert] = t("import.uploads.sure_import.ndjson_invalid", default: "Must be valid NDJSON with at least one record")

        render :show, status: :unprocessable_entity
      end
    end

    def update_monarch_import_upload
      files = params.fetch(:import, {}).permit(:balances_file, :transactions_file)
      balances, transactions = files[:balances_file], files[:transactions_file]

      error = if balances.blank?
        t("import.uploads.update.monarch_balances_required")
      elsif [ balances, transactions ].compact.any? { |file| file.size > Import::MAX_CSV_SIZE }
        t("imports.create.file_too_large", max_size: Import::MAX_CSV_SIZE / 1.megabyte)
      elsif [ balances, transactions ].compact.any? { |file| !Import::ALLOWED_CSV_MIME_TYPES.include?(file.content_type) }
        t("imports.create.invalid_file_type")
      end

      unless error
        begin
          @import.attach_exports!(balances_csv: balances.read, transactions_csv: transactions&.read)
          redirect_to import_configuration_path(@import), notice: t("import.uploads.update.monarch_uploaded")
          return
        rescue MonarchImport::Exports::Error => e
          error = e.message
        end
      end

      flash.now[:alert] = error
      render :show, status: :unprocessable_entity
    end

    def set_import
      @import = viewable_imports.find(params[:import_id])
    end

    def handle_qif_upload
      unless QifParser.valid?(csv_str)
        flash.now[:alert] = "Must be a valid QIF file"
        render :show, status: :unprocessable_entity and return
      end

      normalized_qif = QifParser.normalize_encoding(csv_str)

      unless import_account_id.present? || QifParser.parse_accounts(normalized_qif).any?
        flash.now[:alert] = t(".qif_account_required")
        render :show, status: :unprocessable_entity and return
      end

      ActiveRecord::Base.transaction do
        @import.account = accessible_accounts.find(import_account_id) if import_account_id.present?
        @import.raw_file_str = normalized_qif
        @import.save!(validate: false)
        @import.generate_rows_from_csv
        @import.sync_mappings
      end

      redirect_to import_qif_category_selection_path(@import), notice: t(".qif_uploaded")
    end

    def handle_ofx_upload
      target_account = import_account_id.present? ? accessible_accounts.find(import_account_id) : @import.account
      converted_csv = OfxParser.to_csv(csv_str, fallback_currency: target_account&.currency || Current.family.currency)

      unless csv_valid?(converted_csv, col_sep: ",")
        flash.now[:alert] = t("import.uploads.show.ofx_invalid", default: "Must be a valid OFX/QFX file with at least one transaction")
        render :show, status: :unprocessable_entity and return
      end

      @import.account = target_account
      @import.assign_attributes(
        raw_file_str: converted_csv,
        col_sep: ",",
        date_format: "%Y-%m-%d",
        number_format: "1,234.56",
        amount_type_strategy: "signed_amount",
        signage_convention: "inflows_positive",
        rows_to_skip: 0,
        date_col_label: "date",
        amount_col_label: "amount",
        name_col_label: "name",
        currency_col_label: "currency",
        notes_col_label: "notes"
      )
      @import.save!(validate: false)

      redirect_to import_configuration_path(@import, template_hint: true), notice: t("imports.create.csv_uploaded")
    end

    def csv_str
      @csv_str ||= upload_params[:import_file]&.read || upload_params[:raw_file_str]
    end

    def csv_valid?(str, col_sep: upload_params[:col_sep])
      begin
        csv = Import.parse_csv_str(str, col_sep: col_sep)
        return false if csv.headers.empty?
        return false if csv.count == 0
        true
      rescue CSV::MalformedCSVError
        false
      end
    end

    def ndjson_valid?(str)
      return false if str.blank?

      # Check at least first line is valid NDJSON
      first_line = str.lines.first&.strip
      return false if first_line.blank?

      begin
        record = JSON.parse(first_line)
        record.key?("type") && record.key?("data")
      rescue JSON::ParserError
        false
      end
    end

    def upload_params
      params.require(:import).permit(:raw_file_str, :import_file, :ndjson_file, :col_sep)
    end

    def import_account_id
      params.require(:import).permit(:account_id)[:account_id]
    end
end
