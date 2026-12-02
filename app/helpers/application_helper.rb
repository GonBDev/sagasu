module ApplicationHelper
  def account_initials(user)
    name_parts = user.name.to_s.split
    initials = [name_parts.first, (name_parts.last if name_parts.size > 1)].compact.map(&:first).join
    (initials.presence || user.email.first).to_s.upcase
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
