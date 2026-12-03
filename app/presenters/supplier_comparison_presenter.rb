class SupplierComparisonPresenter
  HistoricalPrice = Struct.new(:amount, :currency, :unit, :purchase_date, :record, keyword_init: true)
  PriceBenchmark = Struct.new(:erp_material, :description, :unit_of_measure, :supplier_count, keyword_init: true)
  HomologationSummary = Struct.new(:record, :label, :state, keyword_init: true)

  class Column
    attr_reader :entry, :supplier, :reviews, :purchases, :homologations, :rationale

    def initialize(entry:, reviews:, purchases:, price_purchases:, homologations:, rationale:, visibility:)
      @entry = entry
      @supplier = entry.supplier
      @reviews = reviews
      @purchases = purchases
      @price_purchases = price_purchases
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
      return "On bidder list" if entry.selected?
      return "Declined" if entry.visible_declined?

      "Comparison candidate"
    end

    def supplier_size
      supplier.size&.humanize
    end

    def capabilities
      Array(supplier.tags).filter_map(&:presence)
    end

    def review_summary
      review_rating_summary.label
    end

    def review_rating_summary
      @review_rating_summary ||= ReviewRatingSummaryPresenter.new(reviews)
    end

    def review_count
      reviews.size
    end

    def homologation_summaries
      homologations
        .group_by(&:homologation_type)
        .values
        .map { |records| records.max_by { |record| [record.certificate_date, record.id] } }
        .sort_by { |record| Homologation.homologation_types.keys.index(record.homologation_type) }
        .map do |record|
          HomologationSummary.new(record:, label: record.type_label, state: record.validity_state)
        end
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

    def prices_visible?
      @visibility.fetch(:prices)
    end

    def purchase_summary
      return if purchases.empty?

      latest = purchases.max_by { |purchase| [purchase.purchase_date || Date.new, purchase.id] }
      date = latest.purchase_date&.to_fs(:medium)
      ["#{purchases.size} relevant PO #{'position'.pluralize(purchases.size)}",
       ("latest #{date}" if date)].compact.join(" · ")
    end

    def historical_price_for(benchmark)
      return unless @visibility.fetch(:prices)

      purchase = @price_purchases[[benchmark.erp_material, benchmark.unit_of_measure]]
      return unless purchase

      HistoricalPrice.new(
        amount: purchase.unit_price / purchase.price_unit,
        currency: purchase.currency,
        unit: purchase.unit_of_measure,
        purchase_date: purchase.purchase_date,
        record: purchase
      )
    end

    def historical_price_count(benchmarks)
      benchmarks.count { |benchmark| historical_price_for(benchmark).present? }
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
      matching_purchases = purchases_by_supplier.fetch(entry.supplier_id, [])
      cited_purchases = evidence.fetch(:purchases, [])
      Column.new(
        entry: entry,
        reviews: reviews_by_supplier.fetch(entry.supplier_id, []),
        purchases: merge_purchases(cited_purchases, matching_purchases),
        price_purchases: @prices_visible ? price_purchases_by_supplier.fetch(entry.supplier_id, {}) : {},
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

  def price_benchmarks
    @price_benchmarks ||= benchmark_candidates
  end

  def prices_visible?
    @prices_visible
  end

  def materials
    @materials ||= item_group.items.order(:id).to_a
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

  def merge_purchases(cited_purchases, matching_purchases)
    (cited_purchases + matching_purchases)
      .uniq(&:id)
      .sort_by { |purchase| [purchase.purchase_date || Date.new, purchase.id] }
      .reverse
  end

  def benchmark_candidates
    return [] unless @prices_visible

    seen = {}
    materials.filter_map do |item|
      next if item.erp_material.blank?

      key = [item.erp_material, item.unit_of_measure]
      next if seen[key]

      seen[key] = true

      eligible = eligible_price_purchases.select do |purchase|
        purchase.erp_material == item.erp_material && purchase.unit_of_measure == item.unit_of_measure
      end
      supplier_count = eligible.map(&:supplier_erp_vendor_id).uniq.size
      next if supplier_count.zero?

      PriceBenchmark.new(erp_material: item.erp_material, description: item.description,
                         unit_of_measure: item.unit_of_measure, supplier_count:)
    end
  end

  def price_purchases_by_supplier
    @price_purchases_by_supplier ||= begin
      grouped = eligible_price_purchases.group_by do |purchase|
        [supplier_id_by_vendor[purchase.supplier_erp_vendor_id], purchase.erp_material, purchase.unit_of_measure]
      end
      grouped.each_with_object({}) do |((supplier_id, erp_material, unit), records), indexed|
        indexed[supplier_id] ||= {}
        indexed[supplier_id][[erp_material, unit]] = records.max_by do |record|
          [record.purchase_date || Date.new, record.id]
        end
      end
    end
  end

  def valid_price_unit?(record)
    record.price_unit.present? && record.price_unit.positive?
  end

  def eligible_price_purchases
    @eligible_price_purchases ||= purchases_by_supplier.values.flatten.select do |record|
      record.status.in?(%w[purchased delivered]) && record.unit_price.present? && valid_price_unit?(record) &&
        record.currency.present? && record.unit_of_measure.present?
    end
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
                                 material_codes = materials.filter_map { |item| item.erp_material.presence }.uniq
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
