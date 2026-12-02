class SuppliersController < ApplicationController
  PER_PAGE = 24
  DISPLAY_MODES = %w[grid table].freeze
  after_action :verify_authorized
  after_action :verify_policy_scoped, only: :show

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
    @reviews = visible_reviews
    @review = @supplier.reviews.build
  end

  private

  def visible_reviews
    policy_scope(@supplier.reviews)
      .includes(:project, user: { avatar_attachment: :blob })
      .order(created_at: :desc, id: :desc)
  end
end
