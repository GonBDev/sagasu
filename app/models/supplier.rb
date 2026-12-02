class Supplier < ApplicationRecord
  normalizes :erp_vendor_id, with: ->(value) { value.strip.presence }

  validates :name, presence: true
  validates :erp_vendor_id, uniqueness: true, allow_nil: true

  enum :size, {
    big: "big",
    mid: "mid",
    small: "small"
  }, validate: { allow_nil: true }

  def vendor_reference
    erp_vendor_id.presence || id&.to_s
  end

  has_many :reviews
  has_many :purchase_histories,
           primary_key: :erp_vendor_id,
           foreign_key: :supplier_erp_vendor_id
  has_many :homologations,
           primary_key: :erp_vendor_id,
           foreign_key: :supplier_erp_vendor_id

  def most_recent_purchase
    purchase_histories.recent_first.first
  end

  def current_homologations(on: Date.current)
    homologations.date_valid_on(on)
  end

  def expired_homologations(on: Date.current)
    homologations.expired_on(on)
  end

  def homologations_expiring_within(days = Homologation::EXPIRATION_WARNING_DAYS, from: Date.current)
    homologations.expiring_within(days, from: from)
  end

  def self.search_catalog(query)
    directory_search(query).where(active: true)
  end

  def self.directory_search(query)
    pattern = "%#{sanitize_sql_like(query)}%"
    where(<<~SQL, pattern: pattern)
      suppliers.name ILIKE :pattern OR suppliers.erp_vendor_id ILIKE :pattern OR
      suppliers.category ILIKE :pattern OR EXISTS (
        SELECT 1 FROM unnest(suppliers.tags) AS catalog_tag(value)
        WHERE catalog_tag.value ILIKE :pattern
      )
    SQL
  end

  def self.filter_directory(category: nil, country: nil, location: nil, size: nil, status: nil)
    relation = all
    relation = relation.where(category: category) if category.present?
    relation = relation.where(country_code: country) if country.present?
    relation = relation.where("city = :location OR state_name = :location", location: location) if location.present?
    relation = relation.where(size: size) if size.present?
    relation = relation.where(active: status == "active") if status.in?(%w[active inactive])
    relation
  end
end
