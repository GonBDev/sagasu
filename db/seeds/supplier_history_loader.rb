require "yaml"

class SupplierHistoryLoader
  PURCHASE_PATH = Rails.root.join("db/seed-purchase-histories.yml")
  HOMOLOGATION_PATH = Rails.root.join("db/seed-homologations.yml")

  PURCHASE_FIELDS = %w[
    po_order po_position supplier_erp_vendor_id buyer purchase_date erp_material description
    unit_of_measure quantity currency unit_price price_unit subtotal status source_system last_synced_at
  ].freeze
  HOMOLOGATION_FIELDS = %w[
    supplier_erp_vendor_id certificate_number certificate_date expiration_date certification_office
    homologation_type notes source_system last_synced_at
  ].freeze

  def self.load!(purchase_path: PURCHASE_PATH, homologation_path: HOMOLOGATION_PATH)
    new(purchase_path:, homologation_path:).load!
  end

  def initialize(purchase_path:, homologation_path:)
    @purchase_path = Pathname(purchase_path)
    @homologation_path = Pathname(homologation_path)
  end

  def load!
    result = {}
    ActiveRecord::Base.transaction do
      result[:purchase_histories] = import(
        PurchaseHistory, @purchase_path, "purchase_histories", PURCHASE_FIELDS,
        %w[source_system po_order po_position]
      )
      result[:homologations] = import(
        Homologation, @homologation_path, "homologations", HOMOLOGATION_FIELDS,
        %w[source_system supplier_erp_vendor_id certification_office certificate_number]
      )
    end
    result
  end

  private

  def import(model, path, root_key, allowed_fields, identity_fields)
    rows = read_rows(path, root_key)
    created = 0
    unchanged = 0

    rows.each.with_index(1) do |row, number|
      location = "#{path.basename}, #{root_key.singularize} entry #{number}"
      validate_row!(row, allowed_fields, identity_fields, location)
      identity = row.slice(*identity_fields)
      record = model.find_or_initialize_by(identity)

      if record.new_record?
        record.assign_attributes(row.except(*identity_fields))
        record.save!
        created += 1
      elsif same_external_record?(record, row, allowed_fields)
        unchanged += 1
      else
        raise ArgumentError, "#{location}: existing external record differs and was not overwritten"
      end
    rescue ActiveRecord::RecordInvalid => error
      raise ArgumentError, "#{location}: #{error.record.errors.full_messages.to_sentence}"
    end

    { rows: rows.size, created:, unchanged: }
  end

  def read_rows(path, root_key)
    data = YAML.safe_load_file(path)
    rows = data[root_key] if data.is_a?(Hash)
    raise ArgumentError, "#{path.basename}: expected a #{root_key} list" unless rows.is_a?(Array)

    rows
  end

  def validate_row!(row, allowed_fields, identity_fields, location)
    raise ArgumentError, "#{location}: expected a mapping" unless row.is_a?(Hash)

    unknown_fields = row.keys - allowed_fields
    raise ArgumentError, "#{location}: unknown fields #{unknown_fields.join(', ')}" if unknown_fields.any?

    identity_fields.each do |field|
      value = row[field]
      raise ArgumentError, "#{location}: #{field} must be a nonblank string" unless value.is_a?(String) && value.present?
    end
  end

  def same_external_record?(record, attributes, fields)
    candidate = record.class.new(attributes)
    fields.all? { |field| record.public_send(field) == candidate.public_send(field) }
  end
end
