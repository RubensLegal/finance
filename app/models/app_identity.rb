# The name and icon the whole installation shows. Both are optional: without
# them the configured product name and the bundled icon files apply.
class AppIdentity
  class Error < StandardError
    attr_reader :reason

    def initialize(reason)
      @reason = reason
      super(reason.to_s)
    end
  end

  NAME_LIMIT = 30
  # The name also goes into the mailers' From header, so no quoting characters.
  NAME_FORMAT = /\A[\p{L}\p{M}\p{N} .&'()\-]+\z/
  MIN_SIDE = 512
  MAX_SIDE = 4096
  MAX_BYTES = 2.megabytes
  WHITE = [ 255, 255, 255 ].freeze

  # size in pixels, the bundled file used without a custom icon, whether
  # transparency is flattened (iOS paints it black), and the artwork's share of
  # the canvas (launchers crop maskable icons to their own shape).
  Variant = Data.define(:size, :default_file, :opaque, :artwork)
  VARIANTS = {
    "32" => Variant.new(32, "favicon-32x32.png", false, 1.0),
    "192" => Variant.new(192, "android-chrome-192x192.png", false, 1.0),
    "512" => Variant.new(512, "logo-pwa.png", false, 1.0),
    "apple-touch" => Variant.new(180, "apple-touch-icon.png", true, 1.0),
    "maskable" => Variant.new(512, "logo-pwa-maskable.png", true, 0.59)
  }.freeze

  class << self
    def name
      Setting.app_name.presence || Rails.configuration.x.product_name
    end

    def custom_icon?
      Setting.app_icon_blob_id.present?
    end

    def customized?
      Setting.app_name.present? || custom_icon?
    end

    def icon_path(variant)
      spec = VARIANTS.fetch(variant)
      return "/#{spec.default_file}" unless custom_icon?

      "/app-icon/#{variant}.png?v=#{Setting.app_icon_blob_id}"
    end

    # A blank name restores the configured one; no file keeps the current icon.
    # Both are checked before either is saved.
    def update!(name:, icon: nil)
      name = name.to_s.squish
      raise Error, :invalid_name if name.present? && (name.length > NAME_LIMIT || !name.match?(NAME_FORMAT))

      png = normalize(icon) if icon.present?

      Setting.app_name = name == Rails.configuration.x.product_name ? nil : name.presence
      replace_icon(png) if png
    end

    def reset!
      Setting.app_name = nil
      replace_icon(nil)
    end

    # PNG bytes of the custom icon for a variant, or nil without one.
    def render_icon(variant)
      spec = VARIANTS.fetch(variant)
      blob = icon_blob
      return unless blob

      Rails.cache.fetch([ "app_identity_icon", blob.id, variant ]) { resize(blob.download, spec) }
    end

    private
      def icon_blob
        ActiveStorage::Blob.find_by(id: Setting.app_icon_blob_id) if custom_icon?
      end

      # Only the PNG loader may open an upload, whatever it claims to be. The
      # image is re-encoded, which drops its metadata.
      def normalize(upload)
        raise Error, :too_large if upload.size > MAX_BYTES

        image = Vips::Image.pngload_buffer(upload.read)
        raise Error, :not_square unless image.width == image.height
        raise Error, :wrong_size unless image.width.between?(MIN_SIDE, MAX_SIDE)

        image.thumbnail_image(MIN_SIDE).colourspace(:srgb).write_to_buffer(".png", strip: true)
      rescue Vips::Error
        raise Error, :not_png
      end

      def resize(png, spec)
        side = (spec.size * spec.artwork).round
        image = Vips::Image.pngload_buffer(png).thumbnail_image(side)
        image = image.flatten(background: WHITE) if spec.opaque && image.has_alpha?

        if side < spec.size
          offset = (spec.size - side) / 2
          image = image.embed(offset, offset, spec.size, spec.size, extend: :background, background: WHITE)
        end

        image.write_to_buffer(".png")
      end

      def replace_icon(png)
        previous = icon_blob
        blob = png && ActiveStorage::Blob.create_and_upload!(
          io: StringIO.new(png), filename: "app-icon.png", content_type: "image/png", identify: false
        )
        Setting.app_icon_blob_id = blob&.id
        previous&.purge_later
      end
  end
end
