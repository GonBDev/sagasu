class Homologation < ApplicationRecord
  EXPIRATION_WARNING_DAYS = 30
  HOMOLOGATION_LABELS = {
    "preliminary" => "Preliminary",
    "full_goods" => "Full-Goods",
    "full_services_general" => "Full-Services-General",
    "full_services_onsite" => "Full-Services-OnSite"
  }.freeze

  belongs_to :supplier,
             primary_key: :erp_vendor_id,
             foreign_key: :supplier_erp_vendor_id,
             optional: true

  enum :homologation_type, {
    preliminary: "preliminary",
    full_goods: "full_goods",
    full_services_general: "full_services_general",
    full_services_onsite: "full_services_onsite"
  }, validate: true

  normalizes :supplier_erp_vendor_id, :certificate_number, :certification_office, :source_system,
             with: ->(value) { value.strip.presence }

  validates :supplier_erp_vendor_id, :certificate_date, :expiration_date,
            :certification_office, :source_system, presence: true
  validates :certificate_number,
            uniqueness: { scope: %i[source_system supplier_erp_vendor_id certification_office] },
            allow_nil: true
  validate :expiration_not_before_certificate

  scope :recent_first, -> { order(certificate_date: :desc, id: :desc) }
  scope :date_valid_on, lambda { |date = Date.current|
    where("certificate_date <= ? AND expiration_date >= ?", date, date)
  }
  scope :expired_on, ->(date = Date.current) { where(expiration_date: ...date) }
  scope :expiring_within, lambda { |days = EXPIRATION_WARNING_DAYS, from: Date.current|
    where(expiration_date: from..(from + days.days))
  }

  def validity_state(on: Date.current, warning_days: EXPIRATION_WARNING_DAYS)
    return :not_yet_valid if on < certificate_date
    return :expired if on > expiration_date
    return :expiring_soon if expiration_date <= on + warning_days.days

    :valid
  end

  def date_valid?(on: Date.current)
    certificate_date <= on && expiration_date >= on
  end

  def type_label
    HOMOLOGATION_LABELS[homologation_type]
  end

  def covers_goods?
    full_goods?
  end

  def covers_services?
    full_services_general? || full_services_onsite?
  end

  def covers_general_services?
    full_services_general?
  end

  def covers_onsite_services?
    full_services_onsite?
  end

  private

  def expiration_not_before_certificate
    return if certificate_date.blank? || expiration_date.blank? || expiration_date >= certificate_date

    errors.add(:expiration_date, "must be on or after the certificate date")
  end
end
