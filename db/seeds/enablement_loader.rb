require "yaml"

module EnablementLoader
  module_function

  def load!(path = Rails.root.join("db/seed-enablement.yml"))
    data = YAML.safe_load_file(path)

    ReferenceList.transaction do
      data.fetch("reference_lists").each do |list_attributes|
        list = ReferenceList.find_or_create_by!(code: list_attributes.fetch("code")) do |record|
          record.name = list_attributes.fetch("name")
          record.description = list_attributes["description"]
        end

        list_attributes.fetch("values").each do |value_attributes|
          list.reference_values.find_or_create_by!(code: value_attributes.fetch("code")) do |record|
            record.label = value_attributes.fetch("label")
            record.active = value_attributes.fetch("active", true)
            record.position = value_attributes.fetch("position", 0)
            record.metadata = value_attributes.fetch("metadata", {})
          end
        end
      end
    end
  end
end
