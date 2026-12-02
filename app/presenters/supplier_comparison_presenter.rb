class SupplierComparisonPresenter
  HistoricalPrice = Struct.new(:amount, :currency, :unit, :purchase_date, keyword_init: true)

  class Column
    attr_reader :entry, :supplier, :reviews, :purchases, :homologations, :rationale

    def initialize(entry:, reviews:, purchases:, homologations:, rationale:, visibility:)
      @entry = entry
      @supplier = entry.supplier
      @reviews = reviews
      @purchases = purchases
      @homologations = homologations
      @rationale = rationale
      @visibility = visibility
    end

    def location
      [supplier.city, supplier.state_name, supplier.country_code].filter_map(&:presence).uniq.join(", ").presence
    end

    def origin
      entry.ai? ? "AI suggestion" : "Manual"
    end

    def bidder_list_status
      entry.selected? ? "On bidder list" : "Comparison candidate"
    end

    def supplier_size
      supplier.size&.humanize
    end

    def capabilities
      Array(supplier.tags).filter_map(&:presence)
    end

    def active_status
      return "To confirm" if supplier.active.nil?

      supplier.active? ? "Active" : "Inactive"
    end

    def review_summary
      verified = reviews.select { |review| review.verified? && review.rating.present? }
      unverified_count = reviews.count(&:unverified?)
      parts = []
      if verified.any?
        average = verified.sum(&:rating).fdiv(verified.size)
        parts << format(
          "%<average>.1f/5 from %<count>d verified %<noun>s",
          average: average, count: verified.size, noun: "review".pluralize(verified.size)
        )
      end
      parts << "#{unverified_count} unverified #{'review'.pluralize(unverified_count)}" if unverified_count.positive?
      parts.join(" · ").presence
    end

    def homologation_summary
      certificate = preferred_homologation
      return unless certificate

      scope = certificate.preliminary? ? "Preliminary" : certificate.homologation_type.humanize
      state = certificate.validity_state.to_s.humanize
      "#{certificate.certification_office} · #{scope} · #{state}"
    end

    def homologation_state
      preferred_homologation&.validity_state || :missing
    end

    def reviews_linkable?
      @visibility.fetch(:reviews)
    end

    def history_linkable?
      @visibility.fetch(:history)
    end

    def homologations_linkable?
      @visibility.fetch(:homologations)
    end

    def purchase_summary
      return if purchases.empty?

      latest = purchases.max_by { |purchase| [purchase.purchase_date || Date.new, purchase.id] }
      date = latest.purchase_date&.to_fs(:medium)
      ["#{purchases.size} relevant PO #{'position'.pluralize(purchases.size)}",
       ("latest #{date}" if date)].compact.join(" · ")
    end

    def historical_price
      return unless @visibility.fetch(:prices)

      purchase = purchases.find do |record|
        record.unit_price.present? && record.price_unit.present? && record.currency.present? &&
          record.unit_of_measure.present?
      end
      return unless purchase

      HistoricalPrice.new(
        amount: purchase.unit_price / purchase.price_unit,
        currency: purchase.currency,
        unit: purchase.unit_of_measure,
        purchase_date: purchase.purchase_date
      )
    end

    private

    def preferred_homologation
      homologations.find { |record| %i[valid expiring_soon].include?(record.validity_state) } || homologations.first
    end
  end

  attr_reader :item_group

  def initialize(item_group, user:)
    @item_group = item_group
    @user = user
    supplier_policy = SupplierPolicy.new(user, Supplier)
    @purchase_history_visible = supplier_policy.view_purchase_history?
    @homologations_visible = supplier_policy.view_homologations?
    @prices_visible = supplier_policy.view_purchase_prices?
    @reviews_visible = ReviewPolicy.new(user, Review).index?
  end

  def columns
    @columns ||= entries.map do |entry|
      evidence = evidence_by_entry.fetch(entry.id, {})
      rationale = entry.ai_reason if entry.ai_suggested? && evidence.fetch(:explanation_authorized, false)
      Column.new(
        entry: entry,
        reviews: reviews_by_supplier.fetch(entry.supplier_id, []),
        purchases: purchases_by_supplier.fetch(entry.supplier_id, []),
        homologations: homologations_by_supplier.fetch(entry.supplier_id, []),
        rationale: rationale,
        visibility: {
          history: @purchase_history_visible,
          homologations: @homologations_visible,
          prices: @prices_visible,
          reviews: @reviews_visible
        }
      )
    end
  end

  def comparable?
    columns.size >= 2
  end

  private

  attr_reader :user

  def entries
    @entries ||= item_group.group_suppliers.comparison_candidates
                           .includes(:supplier, :ai_run)
                           .order(selected: :desc, id: :asc)
                           .to_a
  end

  def evidence_by_entry
    @evidence_by_entry ||= SupplierRecommendationEvidenceResolver.new(
      entries.select(&:ai_suggested?), user: user
    ).call
  end

  def reviews_by_supplier
    @reviews_by_supplier ||= if @reviews_visible
                               ReviewPolicy::Scope.new(user, Review).resolve
                                                  .where(supplier_id: supplier_ids)
                                                  .order(created_at: :desc, id: :desc)
                                                  .group_by(&:supplier_id)
                             else
                               {}
                             end
  end

  def purchases_by_supplier
    @purchases_by_supplier ||= if @purchase_history_visible
                                 material_codes = item_group.items
                                                            .where.not(erp_material: [nil, ""])
                                                            .distinct
                                                            .pluck(:erp_material)
                                 if material_codes.empty?
                                   {}
                                 else
                                   PurchaseHistory.where(supplier_erp_vendor_id: vendor_ids,
                                                         erp_material: material_codes)
                                                  .recent_first
                                                  .group_by do |purchase|
                                     supplier_id_by_vendor[purchase.supplier_erp_vendor_id]
                                   end
                                 end
                               else
                                 {}
                               end
  end

  def homologations_by_supplier
    @homologations_by_supplier ||= if @homologations_visible
                                     Homologation.where(supplier_erp_vendor_id: vendor_ids)
                                                 .recent_first
                                                 .group_by do |record|
                                       supplier_id_by_vendor[record.supplier_erp_vendor_id]
                                     end
                                   else
                                     {}
                                   end
  end

  def supplier_ids
    @supplier_ids ||= entries.map(&:supplier_id)
  end

  def supplier_id_by_vendor
    @supplier_id_by_vendor ||= entries.filter_map do |entry|
      [entry.supplier.erp_vendor_id, entry.supplier_id] if entry.supplier.erp_vendor_id.present?
    end.to_h
  end

  def vendor_ids
    supplier_id_by_vendor.keys
  end
end
