require "test_helper"

class AppIdentityTest < ActiveSupport::TestCase
  test "falls back to the configured name and bundled icons" do
    assert_equal Rails.configuration.x.product_name, AppIdentity.name
    assert_equal "/apple-touch-icon.png", AppIdentity.icon_path("apple-touch")
    assert_not AppIdentity.customized?
    assert_nil AppIdentity.render_icon("192")
  end

  test "stores a custom name and icon and renders each size" do
    AppIdentity.update!(name: "  Meu   Caixa ", icon: png(600, 600))

    assert_equal "Meu Caixa", AppIdentity.name
    assert_match %r{\A/app-icon/192\.png\?v=}, AppIdentity.icon_path("192")

    AppIdentity::VARIANTS.each do |key, variant|
      image = Vips::Image.pngload_buffer(AppIdentity.render_icon(key))
      assert_equal [ variant.size, variant.size ], [ image.width, image.height ], key
    end
  end

  test "rejects unusable input without saving any of it" do
    {
      not_square: { name: "Ok", icon: png(600, 512) },
      wrong_size: { name: "Ok", icon: png(100, 100) },
      not_png: { name: "Ok", icon: upload("<svg/>") },
      invalid_name: { name: "Bad\"<name>", icon: png(512, 512) }
    }.each do |reason, input|
      assert_equal reason, assert_raises(AppIdentity::Error) { AppIdentity.update!(**input) }.reason
      assert_not AppIdentity.customized?, reason
    end
  end

  test "reset restores the defaults" do
    AppIdentity.update!(name: "Meu Caixa", icon: png(512, 512))
    AppIdentity.reset!

    assert_not AppIdentity.customized?
  end

  private
    def png(width, height)
      upload(Vips::Image.black(width, height, bands: 3).write_to_buffer(".png"))
    end

    def upload(bytes)
      StringIO.new(bytes)
    end
end
