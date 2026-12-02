class DemoProjectLoader
  PROJECT_FIELDS = %w[title scope client_name client_area budget_amount budget_currency].freeze
  ITEM_FIELDS = %w[description quantity unit_of_measure].freeze

  def self.load!(project_rows:, item_rows:)
    new(project_rows:, item_rows:).load!
  end

  def initialize(project_rows:, item_rows:)
    @project_rows = project_rows
    @item_rows = item_rows
  end

  def load!
    validate_rows!
    result = { projects: { rows: project_rows.size, created: 0, unchanged: 0 },
               items: { rows: item_rows.size, created: 0, unchanged: 0 } }

    Project.transaction do
      projects = load_projects!(result.fetch(:projects))
      load_items!(projects, result.fetch(:items))
    end

    result
  end

  private

  attr_reader :project_rows, :item_rows

  def validate_rows!
    project_slugs = validate_projects!
    validate_items!(project_slugs)
  end

  def validate_projects!
    project_slugs = {}
    project_identities = {}
    project_rows.each.with_index(1) do |row, number|
      validate_mapping!(row, "seed-projects.yml, project entry #{number}")
      slug = required_string!(row, "slug", "seed-projects.yml, project entry #{number}")
      identity = [required_string!(row, "buyer_email", "seed-projects.yml, project entry #{number}"),
                  required_string!(row, "erp_rfq", "seed-projects.yml, project entry #{number}")]
      raise ArgumentError, "seed-projects.yml: duplicate project slug #{slug.inspect}" if project_slugs.key?(slug)
      if project_identities.key?(identity)
        raise ArgumentError, "seed-projects.yml: duplicate buyer/RFQ identity #{identity.inspect}"
      end

      project_slugs[slug] = true
      project_identities[identity] = true
    end
    project_slugs
  end

  def validate_items!(project_slugs)
    material_codes = {}
    item_rows.each.with_index(1) do |row, number|
      location = "seed-items.yml, item entry #{number}"
      validate_mapping!(row, location)
      slug = required_string!(row, "project_slug", location)
      raise ArgumentError, "#{location}: unknown project slug #{slug.inspect}" unless project_slugs.key?(slug)

      erp_material = row.fetch("erp_material").presence
      next unless erp_material

      identity = [slug, erp_material]
      if material_codes.key?(identity)
        raise ArgumentError,
              "#{location}: duplicate ERP material #{erp_material.inspect} for project #{slug.inspect}"
      end
      material_codes[identity] = true
    end
  end

  def load_projects!(counts)
    project_rows.to_h do |row|
      project = load_project!(row, counts)
      [row.fetch("slug"), project]
    end
  end

  def load_project!(row, counts)
    buyer = User.find_by!(email: row.fetch("buyer_email"))
    project = buyer.projects.find_or_initialize_by(erp_rfq: row.fetch("erp_rfq"))
    unless project.new_record?
      counts[:unchanged] += 1
      return project
    end

    project.update!(row.slice(*PROJECT_FIELDS))
    counts[:created] += 1
    project
  end

  def load_items!(projects, counts)
    item_rows.each do |row|
      project = projects.fetch(row.fetch("project_slug"))
      load_item!(project, row, counts)
    end
  end

  def load_item!(project, row, counts)
    attributes = row.slice(*ITEM_FIELDS)
    erp_material = row.fetch("erp_material").presence
    identity = erp_material ? { erp_material: } : attributes.symbolize_keys.merge(erp_material: nil)
    item = project.items.find_or_initialize_by(identity)
    unless item.new_record?
      counts[:unchanged] += 1
      return
    end

    item.assign_attributes(attributes) if erp_material
    item.save!
    counts[:created] += 1
  end

  def validate_mapping!(row, location)
    raise ArgumentError, "#{location}: expected a mapping" unless row.is_a?(Hash)
  end

  def required_string!(row, key, location)
    value = row.fetch(key)
    raise ArgumentError, "#{location}: #{key} must be a nonblank string" unless value.is_a?(String) && value.present?

    value
  end
end
