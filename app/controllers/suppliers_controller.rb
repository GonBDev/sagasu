class SuppliersController < ApplicationController
  PER_PAGE = 24
  PURCHASE_HISTORY_PER_PAGE = 25
  DISPLAY_MODES = %w[grid table].freeze
  PROFILE_SECTIONS = %w[overview purchase_history homologation observations].freeze
  COMPARISON_SECTIONS = {
    "reviews" => "observations",
    "homologations" => "homologation",
    "purchase_history" => "purchase_history"
  }.freeze
  after_action :verify_authorized
  after_action :verify_policy_scoped, only: :show

  rescue_from Pundit::NotAuthorizedError do
    head :forbidden
  end

  def index
    authorize Supplier
    @query = params[:q].to_s.strip
    @filters = {
      category: params[:category].presence,
      country: params[:country].presence,
      location: params[:location].presence,
      size: params[:size].presence_in(Supplier.sizes.keys),
      status: params[:status].presence_in(%w[active inactive])
    }
    @display = params[:display].presence_in(DISPLAY_MODES) || "grid"

    relation = Supplier.filter_directory(**@filters)
    relation = relation.directory_search(@query) if @query.present?
    relation = relation.order(:name, :id)

    @total_count = relation.count
    @total_pages = [(@total_count.to_f / PER_PAGE).ceil, 1].max
    @page = params[:page].to_i.clamp(1, @total_pages)
    @suppliers = relation.offset((@page - 1) * PER_PAGE).limit(PER_PAGE)

    @category_options = Supplier.where.not(category: [nil, ""]).distinct.order(:category).pluck(:category)
    @country_options = Supplier.where.not(country_code: [nil, ""]).distinct.order(:country_code).pluck(:country_code)
    @location_options = Supplier.pluck(:city, :state_name).flatten.compact_blank.uniq.sort
  end

  def show
    @supplier = Supplier.find(params[:id])
    authorize @supplier
    @comparison_section = params[:comparison_section].presence_in(COMPARISON_SECTIONS.keys)
    @section = COMPARISON_SECTIONS[@comparison_section] || params[:section].presence_in(PROFILE_SECTIONS) || "overview"
    @can_view_purchase_history = policy(@supplier).view_purchase_history?
    @can_view_purchase_prices = policy(@supplier).view_purchase_prices?
    @can_view_homologations = policy(@supplier).view_homologations?
    @can_read_reviews = policy(Review).index?

    authorize_profile_section!
    policy_scope(@supplier.reviews)
    load_comparison_context! if comparison_frame_request?

    case @section
    when "overview" then load_overview
    when "purchase_history" then comparison_frame_request? ? load_comparison_purchase_history : load_purchase_history
    when "homologation" then load_homologations
    when "observations" then load_observations
    end

    return unless comparison_frame_request?

    load_comparison_record
    render "suppliers/comparison_details", layout: false
  end

  private

  def authorize_profile_section!
    case @section
    when "purchase_history" then authorize @supplier, :view_purchase_history?
    when "homologation" then authorize @supplier, :view_homologations?
    when "observations" then raise Pundit::NotAuthorizedError unless @can_read_reviews
    end
  end

  def load_overview
    if @can_view_purchase_history
      histories = supplier_purchase_histories
      @purchase_summary = {
        orders: histories.distinct.count(:po_order),
        positions: histories.count,
        committed_positions: histories.where(status: %w[purchased delivered]).count,
        pending_positions: histories.where(status: %w[draft in_approval]).count,
        most_recent_committed_date: histories.where(status: %w[purchased delivered]).maximum(:purchase_date)
      }
    end

    return unless @can_view_homologations

    @current_homologations = supplier_homologations.date_valid_on(Date.current).recent_first.limit(3)
    @future_homologations = supplier_homologations
                            .where(certificate_date: (Date.current + 1.day)..)
                            .recent_first.limit(3)
  end

  def load_purchase_history
    @purchase_filters = {
      date_from: params[:date_from].to_s,
      date_to: params[:date_to].to_s,
      status: params[:status].presence_in(PurchaseHistory.statuses.keys),
      description: params[:description].to_s.strip,
      material: params[:material].to_s.strip,
      currency: params[:currency].to_s.strip,
      po_number: params[:po_number].to_s.strip
    }
    relation = filtered_purchase_histories
    @purchase_count = relation.count
    @purchase_total_pages = [(@purchase_count.to_f / PURCHASE_HISTORY_PER_PAGE).ceil, 1].max
    @purchase_page = params[:page].to_i.clamp(1, @purchase_total_pages)
    page_relation = relation.recent_first.offset((@purchase_page - 1) * PURCHASE_HISTORY_PER_PAGE)
                            .limit(PURCHASE_HISTORY_PER_PAGE)
    unless @can_view_purchase_prices
      page_relation = page_relation.select(*(PurchaseHistory.column_names - %w[unit_price price_unit subtotal]))
    end
    @purchase_histories = page_relation
    @purchase_status_options = PurchaseHistory.statuses.keys
    @purchase_currency_options = supplier_purchase_histories
                                 .where.not(currency: [nil, ""])
                                 .distinct.order(:currency).pluck(:currency)
  end

  def filtered_purchase_histories
    relation = supplier_purchase_histories
    from = parsed_date(@purchase_filters[:date_from])
    to = parsed_date(@purchase_filters[:date_to])
    relation = relation.where(purchase_date: from..) if from
    relation = relation.where(purchase_date: ..to) if to
    relation = relation.where(status: @purchase_filters[:status]) if @purchase_filters[:status]
    relation = ilike_filter(relation, :description, @purchase_filters[:description])
    relation = ilike_filter(relation, :erp_material, @purchase_filters[:material])
    relation = relation.where(currency: @purchase_filters[:currency]) if @purchase_filters[:currency].present?
    ilike_filter(relation, :po_order, @purchase_filters[:po_number])
  end

  def load_homologations
    records = supplier_homologations
    @current_homologations = records.date_valid_on(Date.current).recent_first
    @future_homologations = records.where(certificate_date: (Date.current + 1.day)..).recent_first
    @expired_homologations = records.expired_on(Date.current).recent_first
  end

  def load_observations
    @reviews = visible_reviews
    @review_rating_summary = ReviewRatingSummaryPresenter.new(@reviews)
    @review = @supplier.reviews.build
  end

  def comparison_frame_request?
    @comparison_section.present? && request.headers["Turbo-Frame"] == "comparison-details-frame"
  end

  def load_comparison_context!
    @comparison_project = Project.find(params.require(:comparison_project_id))
    authorize @comparison_project, :show?
    @comparison_item_group = @comparison_project.item_groups.find(params.require(:comparison_item_group_id))
    @comparison_entry = @comparison_item_group.group_suppliers.comparison_candidates.find_by!(supplier: @supplier)
    @comparison_context = {
      project_id: @comparison_project.id,
      item_group_id: @comparison_item_group.id,
      section: @comparison_section
    }
  end

  def load_comparison_purchase_history
    column = SupplierComparisonPresenter.new(@comparison_item_group, user: current_user).columns.find do |candidate|
      candidate.entry.id == @comparison_entry.id
    end
    relation = PurchaseHistory.where(id: column.purchases.map(&:id)).recent_first
    unless @can_view_purchase_prices
      relation = relation.select(*(PurchaseHistory.column_names - %w[unit_price price_unit subtotal]))
    end
    @purchase_histories = relation
    @purchase_count = relation.size
  end

  def load_comparison_record
    record_id = params[:comparison_record_id].presence
    return unless record_id

    @comparison_record = case @comparison_section
                         when "reviews" then @reviews.find { |review| review.id == record_id.to_i }
                         when "homologations" then comparison_homologations.find do |record|
                           record.id == record_id.to_i
                         end
                         when "purchase_history" then @purchase_histories.find { |record| record.id == record_id.to_i }
                         end
    raise ActiveRecord::RecordNotFound unless @comparison_record
  end

  def comparison_homologations
    @current_homologations.to_a + @future_homologations.to_a + @expired_homologations.to_a
  end

  def supplier_purchase_histories
    @supplier.erp_vendor_id.present? ? @supplier.purchase_histories : PurchaseHistory.none
  end

  def supplier_homologations
    @supplier.erp_vendor_id.present? ? @supplier.homologations : Homologation.none
  end

  def parsed_date(value)
    Date.iso8601(value) if value.present?
  rescue Date::Error
    nil
  end

  def ilike_filter(relation, column, value)
    return relation if value.blank?

    pattern = "%#{ActiveRecord::Base.sanitize_sql_like(value)}%"
    quoted_column = PurchaseHistory.connection.quote_column_name(column)
    relation.where("#{quoted_column} ILIKE ?", pattern)
  end

  def visible_reviews
    policy_scope(@supplier.reviews)
      .includes(:project, user: { avatar_attachment: :blob })
      .order(created_at: :desc, id: :desc)
  end
end
