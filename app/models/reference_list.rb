class ReferenceList < ApplicationRecord
  CURRENCIES = "CURRENCIES"
  UNITS_OF_MEASURE = "UNITS_OF_MEASURE"
  DEFINED_CODES = [CURRENCIES, UNITS_OF_MEASURE].freeze

  has_many :reference_values,
           dependent: :restrict_with_error

  attr_readonly :code

  normalizes :code, with: ->(code) { code.strip.upcase }

  validates :code, presence: true, uniqueness: true
  validates :name, presence: true

  def self.values_for(code)
    find_by!(code: code)
      .reference_values
      .active
      .ordered
  end

  def self.codes_for(code)
    values_for(code).pluck(:code)
  end
end
