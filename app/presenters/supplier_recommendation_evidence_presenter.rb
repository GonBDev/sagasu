class SupplierRecommendationEvidencePresenter
  MAX_TAGS = 5

  def initialize(suggestion, evidence)
    @suggestion = suggestion
    @evidence = evidence
  end

  def tags
    candidates = []
    candidates << capability_tag if capability_tag
    candidates.concat(purchase_tags)
    candidates.concat(homologation_tags)
    candidates << observation_tag if observation_tag
    candidates << missing_evidence_tag if candidates.empty? && missing_evidence_tag
    candidates.compact.first(MAX_TAGS)
  end

  def explanation_authorized?
    evidence.fetch(:explanation_authorized, true)
  end

  def legacy?
    evidence.fetch(:legacy, false)
  end

  private

  attr_reader :suggestion, :evidence

  def capability_tag
    label = suggestion.supplier.category.presence || Array(suggestion.supplier.tags).first
    tag("fa-puzzle-piece", label, "fact") if label
  end

  def purchase_tags
    purchases = evidence.fetch(:purchases, [])
    return [] if purchases.empty?

    tags = [tag("fa-cart-shopping", "#{purchases.size} cited PO #{'position'.pluralize(purchases.size)}", "fact")]
    delivered = purchases.count(&:delivered?)
    purchased = purchases.count(&:purchased?)
    pending = purchases.count { |purchase| purchase.draft? || purchase.in_approval? }
    tags << tag("fa-truck", "#{delivered} delivered", "positive") if delivered.positive?
    tags << tag("fa-file-signature", "#{purchased} purchased", "fact") if delivered.zero? && purchased.positive?
    tags << tag("fa-clock", "#{pending} pending PO #{'position'.pluralize(pending)}", "warning") if pending.positive?
    tags
  end

  def homologation_tags
    evidence.fetch(:homologations, []).first(2).map do |certificate|
      state = certificate.validity_state
      scope = certificate.preliminary? ? "Preliminary" : certificate.homologation_type.humanize
      tag(certificate_icon(state), "#{certificate.certification_office} · #{scope} · #{state.to_s.humanize}",
          certificate_tone(state))
    end
  end

  def observation_tag
    reviews = evidence.fetch(:reviews, [])
    return if reviews.empty?

    verified = reviews.count(&:verified?)
    label = if verified.positive?
              "#{verified} verified #{'observation'.pluralize(verified)}"
            else
              "#{reviews.size} unverified #{'observation'.pluralize(reviews.size)}"
            end
    tag("fa-comment-dots", label, verified.positive? ? "positive" : "neutral")
  end

  def missing_evidence_tag
    return unless suggestion.ai_suggested?
    return if legacy? || !explanation_authorized?

    tag("fa-circle-info", "No supporting evidence cited", "neutral")
  end

  def certificate_icon(state)
    { valid: "fa-circle-check", expiring_soon: "fa-triangle-exclamation",
      expired: "fa-circle-xmark", not_yet_valid: "fa-clock" }.fetch(state)
  end

  def certificate_tone(state)
    { valid: "positive", expiring_soon: "warning", expired: "danger", not_yet_valid: "fact" }.fetch(state)
  end

  def tag(icon, label, tone)
    { icon: icon, label: label, tone: tone }
  end
end
