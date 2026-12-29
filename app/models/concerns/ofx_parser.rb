# frozen_string_literal: true

require "csv"
require "cgi"

# Parses Open Financial Exchange (OFX 1.x SGML and OFX 2.x XML) and Quicken QFX
# bank and credit-card statements, including Brazilian bank quirks (Windows-1252 /
# ISO-8859-1 encodings, timezone suffixes like [-3:BRT], and comma decimals).
module OfxParser
  CSV_HEADERS = %w[date amount name currency notes].freeze
  MAX_OFX_SIZE = 25.megabytes

  TransactionRecord = Data.define(:date, :amount, :name, :currency, :notes, :fitid, :trntype)

  module_function

  def valid?(raw)
    return false if raw.blank? || raw.bytesize > MAX_OFX_SIZE

    normalized = normalize_encoding(raw)
    normalized.match?(/<OFX[\s>]/i) && normalized.match?(/<STMTTRN[\s>]/i)
  end

  def normalize_encoding(raw)
    str = raw.to_s.dup
    return "" if str.empty?

    declared = str.byteslice(0, 1024)&.force_encoding(Encoding::ASCII_8BIT)
    target_encoding =
      if declared&.match?(/CHARSET:\s*1252|WINDOWS-1252/i)
        Encoding::Windows_1252
      elsif declared&.match?(/CHARSET:\s*8859-1|ISO-8859-1|LATIN1/i)
        Encoding::ISO_8859_1
      else
        Encoding::UTF_8
      end

    if target_encoding == Encoding::UTF_8
      utf8 = str.dup.force_encoding(Encoding::UTF_8)
      return utf8.delete_prefix("\uFEFF").gsub(/\r\n?/, "\n") if utf8.valid_encoding?

      target_encoding = Encoding::Windows_1252
    end

    str.force_encoding(target_encoding)
       .encode(Encoding::UTF_8, invalid: :replace, undef: :replace, replace: "")
       .delete_prefix("\uFEFF")
       .gsub(/\r\n?/, "\n")
  end

  def parse(raw, fallback_currency: "USD")
    return [] unless valid?(raw)

    text = normalize_encoding(raw)
    default_currency = extract_tag(text, "CURDEF")&.upcase.presence || fallback_currency.to_s.upcase.presence || "USD"

    extract_transaction_blocks(text).filter_map do |block|
      build_record(block, default_currency:)
    end
  end

  def to_csv(raw, fallback_currency: "USD")
    records = parse(raw, fallback_currency:)

    CSV.generate(force_quotes: true) do |csv|
      csv << CSV_HEADERS
      records.each do |rec|
        csv << CsvSanitizer.sanitize_row([ rec.date, rec.amount, rec.name, rec.currency, rec.notes ])
      end
    end
  end

  def extract_transaction_blocks(text)
    blocks = []
    scanner_pos = 0

    while (start_match = text.match(/<STMTTRN(?:\s[^>]*)?>/i, scanner_pos))
      content_start = start_match.end(0)
      next_open = text.index(/<STMTTRN(?:\s[^>]*)?>/i, content_start)
      close_tag = text.index(%r{</STMTTRN\s*>}i, content_start)
      list_close = text.index(%r{</BANKTRANLIST\s*>|</CCSTMTTRNRS\s*>|</STMTRS\s*>}i, content_start)

      candidates = [ close_tag, next_open, list_close ].compact
      content_end = candidates.min || text.length
      blocks << text[content_start...content_end]

      scanner_pos = close_tag && close_tag == content_end ? text.index(">", close_tag).to_i + 1 : content_end
      break if scanner_pos <= content_start
    end

    blocks
  end

  def build_record(block, default_currency:)
    date_iso = parse_ofx_date(extract_tag(block, "DTPOSTED") || extract_tag(block, "DTUSER"))
    amount_str = parse_ofx_amount(extract_tag(block, "TRNAMT"))
    return nil if date_iso.nil? || amount_str.nil?

    raw_name = clean_text(extract_tag(block, "NAME") || extract_tag(block, "PAYEE"))
    raw_memo = clean_text(extract_tag(block, "MEMO"))
    fitid = clean_text(extract_tag(block, "FITID"))
    checknum = clean_text(extract_tag(block, "CHECKNUM"))
    trntype = clean_text(extract_tag(block, "TRNTYPE"))
    currency = clean_text(extract_tag(block, "CURRENCY") && extract_tag(block, "CURSYM"))&.upcase.presence || default_currency

    primary_name = raw_name.presence || raw_memo.presence || trntype.presence || "OFX Transaction"
    note_parts = []
    note_parts << raw_memo if raw_memo.present? && raw_memo.casecmp(primary_name) != 0
    note_parts << "Check ##{checknum}" if checknum.present?
    note_parts << "FITID: #{fitid}" if fitid.present?

    TransactionRecord.new(
      date: date_iso,
      amount: amount_str,
      name: primary_name,
      currency: currency,
      notes: note_parts.join(" | ").presence,
      fitid: fitid,
      trntype: trntype
    )
  end

  def extract_tag(source, tag_name)
    return nil if source.blank?

    match = source.match(%r{<#{Regexp.escape(tag_name)}>\s*([^<\r\n]+?)(?:\s*</#{Regexp.escape(tag_name)}\s*>|\s*(?=<)|\s*\z)}im)
    match && match[1]&.strip
  end

  def parse_ofx_date(raw_date)
    return nil if raw_date.blank?

    digits = raw_date.to_s.strip[/\A(\d{8})/, 1]
    return nil unless digits

    year = digits[0, 4].to_i
    month = digits[4, 2].to_i
    day = digits[6, 2].to_i
    Date.new(year, month, day).iso8601
  rescue Date::Error
    nil
  end

  def parse_ofx_amount(raw_amount)
    return nil if raw_amount.blank?

    cleaned = raw_amount.to_s.strip.gsub(/[^\d,.\-+]/, "")
    return nil if cleaned.blank?

    normalized =
      if cleaned.include?(",") && cleaned.include?(".")
        if cleaned.rindex(",") > cleaned.rindex(".")
          # Brazilian/European format: -1.234,56 -> -1234.56
          cleaned.delete(".").tr(",", ".")
        else
          # US format: -1,234.56 -> -1234.56
          cleaned.delete(",")
        end
      elsif cleaned.include?(",")
        # Comma decimal: -149,90 -> -149.90
        cleaned.tr(",", ".")
      else
        cleaned
      end

    decimal = BigDecimal(normalized)
    format("%.2f", decimal)
  rescue ArgumentError
    nil
  end

  def clean_text(value)
    return nil if value.blank?

    CGI.unescapeHTML(value.to_s).gsub(/\s+/, " ").strip.presence
  end
end
