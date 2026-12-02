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
      [entry.id, {
        purchases: records_for(entry, payload, "purchase_history_ids", purchases),
        homologations: records_for(entry, payload, "homologation_ids", homologations),
        reviews: records_for(entry, payload, "review_ids", reviews),
        limitations: Array(payload["limitations"]).grep(String).first(5)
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
end
