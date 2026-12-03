module ApplicationHelper
  def country_flag_emoji(country_code)
    normalized_code = country_code.to_s.strip.upcase
    return unless normalized_code.match?(/\A[A-Z]{2}\z/)

    TZInfo::Country.get(normalized_code)
    normalized_code.chars.map { |character| (character.ord + 127_397).chr(Encoding::UTF_8) }.join
  rescue TZInfo::InvalidCountryCode
    nil
  end

  def comparison_column_classes(column, *classes)
    class_names(
      *classes,
      {
        "supplier-comparison__column--selected" => column.entry.selected?,
        "supplier-comparison__column--declined" => column.entry.visible_declined?,
        "supplier-comparison__column--neutral" => !column.entry.selected? && !column.entry.visible_declined?
      }
    )
  end

  def account_initials(user)
    name_parts = user.name.to_s.split
    initials = [name_parts.first, (name_parts.last if name_parts.size > 1)].compact.map(&:first).join
    (initials.presence || user.email.first).to_s.upcase
  end

  def account_name_with_title(user)
    [user.name.presence || user.email, user.title.presence].compact.join(" - ")
  end

  def homepage_mascot_source
    cloud_name = Cloudinary.config.cloud_name
    return "mascot/success.webp" unless cloud_name == "kfhfyidz"

    Cloudinary::Utils.cloudinary_url("sagasu/site-assets/mascot-success", secure: true, format: "webp")
  end

  def safe_supplier_website_url(value)
    return if value.blank?

    candidate = value.match?(/\Ahttps?:\/\//i) ? value : "https://#{value}"
    uri = URI.parse(candidate)
    candidate if uri.host.present? && uri.scheme.downcase.in?(%w[http https])
  rescue URI::InvalidURIError
    nil
  end
end
