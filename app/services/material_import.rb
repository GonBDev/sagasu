require "bigdecimal"
require "csv"

class MaterialImport
  Result = Struct.new(:rows, :errors, keyword_init: true) do
    def valid?
      errors.empty? && rows.any?
    end
  end

  def self.parse(text)
    result = Result.new(rows: [], errors: [])
    text.to_s.each_line.with_index(1) do |line, number|
      next if line.strip.empty?

      attributes = parse_line(line)
      result.rows << attributes
    rescue ArgumentError, CSV::MalformedCSVError => error
      result.errors << "Line #{number}: #{error.message}"
    end

    result.errors << "Paste at least one material." if result.rows.empty? && result.errors.empty?
    result
  end

  def self.parse_line(line)
    fields = CSV.parse_line(line.chomp, col_sep: ";")
    unless fields&.size == 3
      raise ArgumentError, "Use three fields: description; quantity; unit."
    end

    description, quantity_text, unit = fields.map { |field| field.to_s.strip }
    raise ArgumentError, "Enter a material description." if description.empty?
    raise ArgumentError, "Enter a unit of measure." if unit.empty?

    quantity_pattern = /\A\+?(?:(?:\d{1,3}(?:,\d{3})+|\d+)(?:\.\d+)?|\.\d+)\z/
    normalized_quantity = quantity_text.delete(",")
    unless quantity_text.match?(quantity_pattern) && BigDecimal(normalized_quantity).positive?
      raise ArgumentError, "Enter a quantity greater than zero, using commas only for thousands and a dot for decimals."
    end

    canonical_unit = normalize_unit(unit)
    { description: description, quantity: BigDecimal(normalized_quantity), unit_of_measure: canonical_unit }
  rescue CSV::MalformedCSVError
    raise ArgumentError, "Check the quotes around fields containing semicolons."
  end

  def self.normalize_unit(unit)
    return unit unless ReferenceList.exists?(code: ReferenceList::UNITS_OF_MEASURE)

    canonical = Item.active_units.resolve_code(unit)
    raise ArgumentError, "Review unit #{unit.inspect}; it is unknown or inactive." unless canonical

    canonical
  rescue ReferenceValue::AmbiguousAlias
    raise ArgumentError, "Review unit #{unit.inspect}; it is ambiguous."
  end
  private_class_method :normalize_unit

  private_class_method :parse_line
end
