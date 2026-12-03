require "bigdecimal"
require "csv"

class MaterialImport
  NEW_MATERIAL_MARKER = "New".freeze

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
      result.rows << attributes if attributes
    rescue ArgumentError, CSV::MalformedCSVError => e
      result.errors << "Line #{number}: #{e.message}"
    end

    result.errors << "Paste at least one material." if result.rows.empty? && result.errors.empty?
    result
  end

  def self.parse_line(line)
    fields = parse_fields(line)
    return if header?(fields) || separator?(fields)

    validate_field_count!(fields)
    material_attributes(fields)
  rescue CSV::MalformedCSVError
    raise ArgumentError, "Check the quotes around fields containing delimiters."
  end

  def self.material_attributes(fields)
    erp_material, description, quantity_text, unit = material_fields(fields)
    raise ArgumentError, "Enter a material description." if description.empty?
    raise ArgumentError, "Enter a unit of measure." if unit.empty?

    {
      erp_material: normalize_erp_material(erp_material),
      description: description,
      quantity: parse_quantity(quantity_text),
      unit_of_measure: normalize_unit(unit)
    }
  end

  def self.parse_fields(line)
    stripped = line.chomp.strip
    delimiter = delimiter_for(stripped)
    fields = CSV.parse_line(stripped, col_sep: delimiter)&.map { |field| field.to_s.strip }
    return fields unless delimiter == "|" && fields

    fields.shift if fields.first.empty?
    fields.pop if fields.last.empty?
    fields
  end

  def self.delimiter_for(line)
    return "\t" if line.include?("\t")
    return "|" if line.exclude?(";") && line.include?("|")

    ";"
  end

  def self.material_fields(fields)
    normalized = fields.map { |field| field.to_s.strip }
    return [nil, *normalized] if normalized.size == 3

    normalized
  end

  def self.normalize_erp_material(value)
    code = value.to_s.strip
    return nil if code.empty? || code.casecmp?(NEW_MATERIAL_MARKER)

    code
  end

  def self.parse_quantity(value)
    pattern = /\A\+?(?:(?:\d{1,3}(?:,\d{3})+|\d+)(?:\.\d+)?|\.\d+)\z/
    normalized = value.delete(",")
    return BigDecimal(normalized) if value.match?(pattern) && BigDecimal(normalized).positive?

    raise ArgumentError, "Enter a quantity greater than zero, using commas only for thousands and a dot for decimals."
  end

  def self.header?(fields)
    normalized = fields.to_a.map { |field| field.downcase.gsub(/[^a-z0-9]+/, " ").strip }
    erp_header = normalized.size != 4 || normalized.shift.in?(["erp material", "erp material code", "material code"])

    erp_header && normalized.size == 3 && normalized[0].in?(%w[material description]) &&
      normalized[1].in?(%w[quantity qty]) && normalized[2].in?(["unit", "unit of measure", "uom"])
  end

  def self.separator?(fields)
    fields.present? && fields.all? { |field| field.match?(/\A:?-{3,}:?\z/) }
  end

  def self.validate_field_count!(fields)
    return if fields&.size.in?([3, 4])

    raise ArgumentError, "Use description; quantity; unit or ERP material; description; quantity; unit."
  end

  def self.normalize_unit(unit)
    return unit unless ReferenceList.exists?(code: ReferenceList::UNITS_OF_MEASURE)

    canonical = Item.active_units.resolve_code(unit)
    raise ArgumentError, "Review unit #{unit.inspect}; it is unknown or inactive." unless canonical

    canonical
  rescue ReferenceValue::AmbiguousAlias
    raise ArgumentError, "Review unit #{unit.inspect}; it is ambiguous."
  end
  private_class_method :delimiter_for, :header?, :material_attributes, :material_fields,
                       :normalize_erp_material, :normalize_unit, :parse_fields, :parse_quantity,
                       :separator?, :validate_field_count!

  private_class_method :parse_line
end
