class SupplierRecommendationEvidence
  MAX_CANDIDATES = 30
  MAX_CATALOG_CANDIDATES = 20
  MAX_HISTORY_CANDIDATES = 20
  MAX_PURCHASES_PER_CANDIDATE = 5
  MAX_HOMOLOGATIONS_PER_CANDIDATE = 4
  MAX_REVIEWS_PER_CANDIDATE = 3
  MAX_TEXT_LENGTH = 500
  HISTORY_POOL_LIMIT = 250
  STOP_WORDS = %w[
    and are for from into material materials of or the to with supply project group
  ].freeze
  STATUS_WEIGHT = { "delivered" => 4, "purchased" => 3, "in_approval" => 1, "draft" => 0 }.freeze

  def initialize(item_group, user:)
    @item_group = item_group
    @user = user
  end

  def call
    @materials = item_group.items.order(:id).to_a
    @material_codes = @materials.filter_map { |item| item.erp_material.to_s.strip.presence }.uniq
    @terms = search_terms
    catalog_suppliers = catalog_candidates
    history_records = purchase_history_authorized? ? relevant_purchase_pool : []
    history_suppliers = suppliers_for_history(history_records)
    candidates = merge_candidates(catalog_suppliers, history_suppliers)

    {
      requirements: requirement_payload,
      candidates: candidate_payloads(candidates, history_records),
      limits: {
        candidates: MAX_CANDIDATES,
        purchases_per_candidate: MAX_PURCHASES_PER_CANDIDATE,
        homologations_per_candidate: MAX_HOMOLOGATIONS_PER_CANDIDATE,
        observations_per_candidate: MAX_REVIEWS_PER_CANDIDATE
      }
    }
  end

  private

  attr_reader :item_group, :user

  def requirement_payload
    {
      group_title: bounded(item_group.title),
      materials: @materials.map do |item|
        {
          erp_material: item.erp_material.presence,
          description: bounded(item.description),
          quantity: item.quantity&.to_s("F"),
          unit_of_measure: item.unit_of_measure
        }
      end
    }
  end

  def search_terms
    text = ([item_group.title] + @materials.flat_map { |item| [item.description, item.erp_material] }).compact.join(" ")
    text.downcase.scan(/[[:alnum:]][[:alnum:]_-]+/).reject do |term|
      term.length < 3 || STOP_WORDS.include?(term)
    end.uniq.first(20)
  end

  def catalog_candidates
    relation = Supplier.where(active: true)
    return relation.order(:id).limit(MAX_CATALOG_CANDIDATES).to_a if @terms.empty?

    clauses = @terms.map do
      "concat_ws(' ', name, category, business_activity, description, array_to_string(tags, ' ')) ILIKE ?"
    end
    patterns = @terms.map { |term| "%#{Supplier.sanitize_sql_like(term)}%" }
    suppliers = relation.where(clauses.join(" OR "), *patterns).limit(MAX_CATALOG_CANDIDATES * 3).to_a
    suppliers.sort_by { |supplier| [-catalog_score(supplier), supplier.id] }.first(MAX_CATALOG_CANDIDATES)
  end

  def catalog_score(supplier)
    text = [supplier.name, supplier.category, supplier.business_activity, supplier.description,
            supplier.tags].flatten.join(" ").downcase
    @terms.count { |term| text.include?(term) }
  end

  def relevant_purchase_pool
    relation = PurchaseHistory.where.not(supplier_erp_vendor_id: [nil, ""])
    exact = @material_codes.any? ? relation.where(erp_material: @material_codes) : PurchaseHistory.none
    text = if @terms.any?
             clauses = @terms.map { "description ILIKE ?" }
             patterns = @terms.map { |term| "%#{PurchaseHistory.sanitize_sql_like(term)}%" }
             relation.where(clauses.join(" OR "), *patterns)
           else
             PurchaseHistory.none
           end
    exact_records = exact.order(purchase_date: :desc, id: :desc).limit(HISTORY_POOL_LIMIT).to_a
    text_records = text.order(purchase_date: :desc, id: :desc).limit(HISTORY_POOL_LIMIT).to_a
    (exact_records + text_records).uniq(&:id)
      .sort_by do |record|
      [-purchase_score(record), -(record.purchase_date&.jd || 0),
       record.id]
    end
                                  .first(HISTORY_POOL_LIMIT)
  end

  def suppliers_for_history(history_records)
    vendor_ids = history_records.map(&:supplier_erp_vendor_id).uniq
    Supplier.where(active: true, erp_vendor_id: vendor_ids).to_a
            .sort_by { |supplier| [-history_supplier_score(supplier, history_records), supplier.id] }
            .first(MAX_HISTORY_CANDIDATES)
  end

  def history_supplier_score(supplier, records)
    relevant = records.select { |record| record.supplier_erp_vendor_id == supplier.erp_vendor_id }
    relevant.sum { |record| purchase_score(record) }
  end

  def merge_candidates(catalog, historical)
    merged = []
    [catalog, historical].map(&:dup).then do |sources|
      loop do
        added = false
        sources.each do |source|
          supplier = source.shift
          next unless supplier

          merged << supplier unless merged.any? { |candidate| candidate.id == supplier.id }
          added = true
          return merged if merged.size == MAX_CANDIDATES
        end
        break unless added
      end
    end
    merged
  end

  def candidate_payloads(candidates, history_records)
    supplier_ids = candidates.map(&:id)
    homologations =
      if homologation_authorized?
        Homologation.where(supplier_erp_vendor_id: candidates.map(&:erp_vendor_id))
                    .group_by(&:supplier_erp_vendor_id)
      else
        {}
      end
    reviews = eligible_reviews(supplier_ids).group_by(&:supplier_id)
    history_by_vendor = history_records.group_by(&:supplier_erp_vendor_id)

    candidates.map do |supplier|
      relevant_purchases = history_by_vendor.fetch(supplier.erp_vendor_id, [])
      purchases = ranked_purchases(relevant_purchases)
      {
        supplier_id: supplier.id,
        erp_vendor_id: supplier.erp_vendor_id,
        name: bounded(supplier.name),
        description: bounded(supplier.description),
        category: bounded(supplier.category),
        business_activity: bounded(supplier.business_activity),
        tags: Array(supplier.tags).first(20).map { |tag| bounded(tag, 100) },
        purchase_summary: purchase_summary(relevant_purchases),
        purchase_evidence: purchases.map { |purchase| purchase_payload(purchase) },
        homologation_evidence: ranked_homologations(homologations.fetch(supplier.erp_vendor_id, [])).map do |record|
          homologation_payload(record)
        end,
        observations: reviews.fetch(supplier.id, []).first(MAX_REVIEWS_PER_CANDIDATE).map do |review|
          review_payload(review)
        end
      }
    end
  end

  def ranked_purchases(records)
    records.sort_by { |record| [-purchase_score(record), -(record.purchase_date&.jd || 0), record.id] }
           .first(MAX_PURCHASES_PER_CANDIDATE)
  end

  def purchase_score(record)
    exact = record.erp_material.present? && @material_codes.include?(record.erp_material) ? 100 : 0
    text = record.description.to_s.downcase
    exact + (@terms.count { |term| text.include?(term) } * 10) + STATUS_WEIGHT.fetch(record.status, 0)
  end

  def purchase_summary(purchases)
    committed = purchases.select { |purchase| purchase.status.in?(%w[purchased delivered]) }
    {
      relevant_positions: purchases.size,
      committed_purchase_orders: committed.map(&:po_order).uniq.size,
      delivered_positions: purchases.count(&:delivered?),
      most_recent_purchase_date: purchases.filter_map(&:purchase_date).max&.iso8601
    }
  end

  def purchase_payload(purchase)
    {
      purchase_history_id: purchase.id,
      po_order: purchase.po_order,
      po_position: purchase.po_position,
      erp_material: purchase.erp_material,
      description: bounded(purchase.description),
      purchase_date: purchase.purchase_date&.iso8601,
      status: purchase.status,
      unit_of_measure: purchase.unit_of_measure,
      source_system: purchase.source_system
    }
  end

  def ranked_homologations(records)
    priority = { valid: 0, expiring_soon: 1, not_yet_valid: 2, expired: 3 }
    records.sort_by { |record| [priority.fetch(record.validity_state), -record.expiration_date.jd, record.id] }
           .first(MAX_HOMOLOGATIONS_PER_CANDIDATE)
  end

  def homologation_payload(record)
    {
      homologation_id: record.id,
      certification_office: bounded(record.certification_office, 100),
      certificate_number: bounded(record.certificate_number, 100),
      homologation_type: record.homologation_type,
      homologation_label: record.type_label,
      certificate_date: record.certificate_date.iso8601,
      expiration_date: record.expiration_date.iso8601,
      validity: record.validity_state.to_s,
      covers_goods: record.covers_goods?,
      covers_services: record.covers_services?,
      covers_general_services: record.covers_general_services?,
      covers_onsite_services: record.covers_onsite_services?,
      source_system: record.source_system
    }
  end

  def eligible_reviews(supplier_ids)
    return Review.none unless ReviewPolicy.new(user, Review).index?

    ReviewPolicy::Scope.new(user, Review).resolve
                       .where(supplier_id: supplier_ids, ai_usable: true)
                       .order(created_at: :desc, id: :desc)
                       .limit(supplier_ids.size * MAX_REVIEWS_PER_CANDIDATE)
  end

  def review_payload(review)
    {
      review_id: review.id,
      comment: bounded(review.comment),
      rating: review.rating,
      status: review.status,
      visibility: review.visibility
    }
  end

  def purchase_history_authorized?
    SupplierPolicy.new(user, Supplier).view_purchase_history?
  end

  def homologation_authorized?
    SupplierPolicy.new(user, Supplier).view_homologations?
  end

  def bounded(value, length = MAX_TEXT_LENGTH)
    value.to_s.truncate(length, omission: "…").presence
  end
end
