# frozen_string_literal: true

require "test_helper"

class OfxParserTest < ActionDispatch::IntegrationTest
  SAMPLE_OFX_1X_SGML = <<~OFX
    OFXHEADER:100
    DATA:OFXSGML
    VERSION:102
    SECURITY:NONE
    ENCODING:USASCII
    CHARSET:1252
    COMPRESSION:NONE
    OLDFILEUID:NONE
    NEWFILEUID:NONE

    <OFX>
    <BANKMSGSRSV1>
    <STMTTRNRS>
    <STMTRS>
    <CURDEF>BRL
    <BANKTRANLIST>
    <STMTTRN>
    <TRNTYPE>DEBIT
    <DTPOSTED>20261215103000[-3:BRT]
    <TRNAMT>-1.249,90
    <FITID>202612150001
    <NAME>SUPERMERCADO SAO PAULO
    <MEMO>COMPRA DEBITO PIX
    </STMTTRN>
    <STMTTRN>
    <TRNTYPE>CREDIT
    <DTPOSTED>20261220
    <TRNAMT>5500,00
    <FITID>202612200002
    <MEMO>=SALARIO MENSAL
    </BANKTRANLIST>
    </STMTRS>
    </STMTTRNRS>
    </BANKMSGSRSV1>
    </OFX>
  OFX

  SAMPLE_OFX_2X_XML = <<~XML
    <?xml version="1.0" encoding="UTF-8"?>
    <?OFX OFXHEADER="200" VERSION="211" SECURITY="NONE" OLDFILEUID="NONE" NEWFILEUID="NONE"?>
    <OFX>
      <CREDITCARDMSGSRSV1>
        <CCSTMTTRNRS>
          <CCSTMTRS>
            <CURDEF>BRL</CURDEF>
            <BANKTRANLIST>
              <STMTTRN>
                <TRNTYPE>DEBIT</TRNTYPE>
                <DTPOSTED>20261110120000</DTPOSTED>
                <TRNAMT>-89.50</TRNAMT>
                <FITID>CC-9988</FITID>
                <NAME>PADARIA &amp; CAFE</NAME>
              </STMTTRN>
            </BANKTRANLIST>
          </CCSTMTRS>
        </CCSTMTTRNRS>
      </CREDITCARDMSGSRSV1>
    </OFX>
  XML

  test "parses OFX 1.x SGML with Brazilian comma decimals, unclosed tags, and formula sanitization" do
    assert OfxParser.valid?(SAMPLE_OFX_1X_SGML)
    records = OfxParser.parse(SAMPLE_OFX_1X_SGML)

    assert_equal 2, records.size
    assert_equal "2026-12-15", records.first.date
    assert_equal "-1249.90", records.first.amount
    assert_equal "SUPERMERCADO SAO PAULO", records.first.name
    assert_equal "BRL", records.first.currency
    assert_includes records.first.notes, "COMPRA DEBITO PIX"
    assert_includes records.first.notes, "FITID: 202612150001"

    assert_equal "2026-12-20", records.second.date
    assert_equal "5500.00", records.second.amount

    csv = CSV.parse(OfxParser.to_csv(SAMPLE_OFX_1X_SGML), headers: true)
    assert_equal "'=SALARIO MENSAL", csv[1]["name"], "Formula prefix must be neutralized"
  end

  test "parses OFX 2.x XML and unescapes HTML entities" do
    assert OfxParser.valid?(SAMPLE_OFX_2X_XML)
    records = OfxParser.parse(SAMPLE_OFX_2X_XML)

    assert_equal 1, records.size
    assert_equal "2026-11-10", records.first.date
    assert_equal "-89.50", records.first.amount
    assert_equal "PADARIA & CAFE", records.first.name
    assert_equal "BRL", records.first.currency
  end

  test "TransactionImport upload accepts OFX file and auto-maps columns" do
    user = users(:family_admin)
    sign_in user
    import = user.family.imports.create!(type: "TransactionImport", account: accounts(:depository))

    patch import_upload_url(import), params: {
      import: {
        account_id: accounts(:depository).id,
        import_file: uploaded_file(filename: "extrato.ofx", content_type: "application/x-ofx", content: SAMPLE_OFX_1X_SGML)
      }
    }

    assert_redirected_to import_configuration_path(import, template_hint: true)
    import.reload
    assert_equal "date", import.date_col_label
    assert_equal "amount", import.amount_col_label
    assert_equal "name", import.name_col_label
    assert_equal "%Y-%m-%d", import.date_format
    assert_includes import.raw_file_str, "SUPERMERCADO SAO PAULO"
  end
end
