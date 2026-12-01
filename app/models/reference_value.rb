class ReferenceValue < ApplicationRecord
  class AmbiguousAlias < StandardError; end

  belongs_to :reference_list

  attr_readonly :code, :reference_list_id

  normalizes :code, with: ->(code) { code.strip.upcase }
  normalizes :label, with: ->(label) { label.strip }

  validates :code, presence: true,
                   uniqueness: { scope: :reference_list_id }

  validates :label, presence: true

  validates :position, numericality: {
    only_integer: true,
    greater_than_or_equal_to: 0
  }
  validate :metadata_is_a_mapping
  validate :aliases_are_unambiguous

  scope :active, -> { where(active: true) }

  scope :preferred, -> { where("position > 0") }

  scope :standard, -> { where(position: 0) }

  scope :ordered, lambda {
    order(Arel.sql("CASE WHEN position = 0 THEN 1 ELSE 0 END"))
      .order(:position, :code)
  }

  def self.resolve_code(input)
    normalized = normalize_lookup(input)
    return if normalized.blank?

    matches = active.select do |value|
      ([value.code] + value.aliases).any? { |candidate| normalize_lookup(candidate) == normalized }
    end
    raise AmbiguousAlias, "#{input.inspect} matches more than one active reference value" if matches.many?

    matches.first&.code
  end

  def aliases
    Array(metadata["aliases"]).filter_map { |value| value.to_s.strip.presence }
  end

  def self.normalize_lookup(value)
    value.to_s.strip.downcase
  end
  private_class_method :normalize_lookup

  private

  def metadata_is_a_mapping
    errors.add(:metadata, "must be an object") unless metadata.is_a?(Hash)
  end

  def aliases_are_unambiguous
    return unless reference_list && metadata.is_a?(Hash)

    submitted = ([code] + aliases).map { |value| value.to_s.strip.downcase }.reject(&:blank?).uniq
    conflicts = reference_list.reference_values.where.not(id: id).select do |other|
      (([other.code] + other.aliases).map { |value| value.to_s.strip.downcase } & submitted).any?
    end
    errors.add(:metadata, "aliases conflict with #{conflicts.map(&:code).sort.join(', ')}") if conflicts.any?
  end
end
