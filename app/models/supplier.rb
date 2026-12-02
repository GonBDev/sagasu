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
