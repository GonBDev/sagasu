class SupplierRecommendationEvidenceResolver
  def initialize(entries, user:)
    @entries = entries
    @user = user
  end

  def call
    payloads = entries.to_h { |entry| [entry.id, suggestion_payload(entry)] }
    purchase_ids = payloads.values.flat_map { |payload| Array(payload["purchase_history_ids"]) }.uniq
    homologation_ids = payloads.values.flat_map { |payload| Array(payload["homologation_ids"]) }.uniq
    review_ids = payloads.values.flat_map { |payload| Array(payload["review_ids"]) }.uniq
    purchases = authorized_purchases(purchase_ids).index_by(&:id)
    homologations = authorized_homologations(homologation_ids).index_by(&:id)
    reviews = authorized_reviews(review_ids).index_by(&:id)

    entries.to_h do |entry|
      payload = payloads.fetch(entry.id)
      purchases_for_entry = records_for(entry, payload, "purchase_history_ids", purchases)
      homologations_for_entry = records_for(entry, payload, "homologation_ids", homologations)
      reviews_for_entry = records_for(entry, payload, "review_ids", reviews)
      legacy = legacy_payload?(payload)
      explanation_authorized = reason_matches?(entry, payload) &&
        (legacy || all_citations_authorized?(payload, purchases_for_entry, homologations_for_entry, reviews_for_entry))
      [entry.id, {
        purchases: purchases_for_entry,
        homologations: homologations_for_entry,
        reviews: reviews_for_entry,
        limitations: explanation_authorized ? Array(payload["limitations"]).grep(String).first(5) : [],
        legacy: legacy,
        explanation_authorized: explanation_authorized
      }]
    end
  end

  private

  attr_reader :entries, :user

  def suggestion_payload(entry)
    return {} unless entry.ai_run&.output.present?

    suggestions = JSON.parse(entry.ai_run.output)
    return {} unless suggestions.is_a?(Array)

    suggestions.find { |suggestion| suggestion["supplier_id"] == entry.supplier_id } || {}
  rescue JSON::ParserError
    {}
  end

  def authorized_purchases(ids)
    return PurchaseHistory.none if ids.empty? || !SupplierPolicy.new(user, Supplier).view_purchase_history?

    PurchaseHistory.where(id: ids)
  end

  def authorized_homologations(ids)
    return Homologation.none if ids.empty? || !SupplierPolicy.new(user, Supplier).view_homologations?

    Homologation.where(id: ids)
  end

  def authorized_reviews(ids)
    return Review.none if ids.empty? || !ReviewPolicy.new(user, Review).index?

    ReviewPolicy::Scope.new(user, Review).resolve.where(id: ids, ai_usable: true)
  end

  def records_for(entry, payload, key, records)
    Array(payload[key]).filter_map do |id|
      record = records[id]
      same_supplier = if record.is_a?(Review)
                        record.supplier_id == entry.supplier_id
                      else
                        record&.supplier_erp_vendor_id == entry.supplier.erp_vendor_id
                      end
      record if record && same_supplier
    end
  end

  def legacy_payload?(payload)
    %w[purchase_history_ids homologation_ids review_ids limitations].none? { |key| payload.key?(key) }
  end

  def all_citations_authorized?(payload, purchases, homologations, reviews)
    return false unless valid_citation_arrays?(payload)

    citation_count(payload, "purchase_history_ids") == purchases.size &&
      citation_count(payload, "homologation_ids") == homologations.size &&
      citation_count(payload, "review_ids") == reviews.size
  end

  def citation_count(payload, key)
    payload.fetch(key).uniq.size
  end

  def valid_citation_arrays?(payload)
    %w[purchase_history_ids homologation_ids review_ids].all? do |key|
      ids = payload[key]
      ids.is_a?(Array) && ids.all?(Integer) && ids.uniq == ids
    end
  end

  def reason_matches?(entry, payload)
    payload.empty? || payload["reason"] == entry.ai_reason
  end
end
