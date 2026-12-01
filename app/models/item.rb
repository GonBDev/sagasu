class Item < ApplicationRecord
  belongs_to :project
  belongs_to :item_group, optional: true

  validate :item_group_belongs_to_project
  before_validation :normalize_unit_of_measure, if: :validate_unit_of_measure?

  validates :description, :unit_of_measure, presence: true
  validates :quantity, numericality: { greater_than: 0 }
  validate :unit_of_measure_is_active, if: :validate_unit_of_measure?

  def self.active_units
    ReferenceList.values_for(ReferenceList::UNITS_OF_MEASURE)
  rescue ActiveRecord::RecordNotFound
    ReferenceValue.none
  end

  private

  def validate_unit_of_measure?
    unit_of_measure.present? && (new_record? || will_save_change_to_unit_of_measure?)
  end

  def normalize_unit_of_measure
    return unless ReferenceList.exists?(code: ReferenceList::UNITS_OF_MEASURE)

    resolved = self.class.active_units.resolve_code(unit_of_measure)
    self.unit_of_measure = resolved if resolved
  rescue ReferenceValue::AmbiguousAlias
    # Keep the submitted value so validation can present a normal field error.
  end

  def unit_of_measure_is_active
    return unless ReferenceList.exists?(code: ReferenceList::UNITS_OF_MEASURE)
    return if self.class.active_units.exists?(code: unit_of_measure)

    errors.add(:unit_of_measure, "must be a recognized active unit")
  end

  def item_group_belongs_to_project
    return if item_group.nil? || item_group.project == project

    errors.add(:item_group, "must belong to the same project")
  end
end
