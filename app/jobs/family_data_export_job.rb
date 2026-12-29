class FamilyDataExportJob < ApplicationJob
  queue_as :default

  def perform(family_export)
    # Terminal statuses own the record: a redelivered job must not restart a
    # completed export, and one the reaper already failed stays failed.
    # A processing export is allowed through — graceful worker shutdowns
    # re-enqueue in-flight jobs, and that redelivery is what completes it.
    return if family_export.completed? || family_export.failed?

    family_export.update!(status: :processing)

    exporter = Family::DataExporter.new(family_export.family, user: family_export.user)
    exporter.generate_export do |zip_file|
      family_export.export_file.attach(
        io: zip_file,
        filename: family_export.filename,
        content_type: "application/zip"
      )
    end

    family_export.update!(status: :completed)
  rescue => e
    Rails.logger.error "Family export failed: #{e.message}"
    Rails.logger.error e.backtrace.join("\n")
    family_export.update!(status: :failed)
  end
end
