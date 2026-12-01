class SuppliersController < ApplicationController
  after_action :verify_authorized
  after_action :verify_policy_scoped, only: :show

  def index
    authorize Supplier
    @query = params[:q].to_s.strip
    @suppliers = @query.present? ? Supplier.search_catalog(@query) : Supplier.order(:name)
  end

  def show
    @supplier = Supplier.find(params[:id])
    authorize @supplier
    @reviews = policy_scope(@supplier.reviews).includes(:user).order(created_at: :desc, id: :desc)
    @review = @supplier.reviews.build
  end
end
