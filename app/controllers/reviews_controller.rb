class ReviewsController < ApplicationController
  before_action :load_supplier
  before_action :load_review, only: %i[edit update destroy]
  after_action :verify_authorized

  rescue_from Pundit::NotAuthorizedError do
    head :forbidden
  end

  def create
    @review = @supplier.reviews.build(
      user: current_user, visibility: :organization, status: :unverified, ai_usable: false
    )
    authorize @review
    @review.assign_attributes(review_params)

    return redirect_to_reviews("Review added.") if @review.save

    @reviews = policy_scope(@supplier.reviews)
               .includes(:project, user: { avatar_attachment: :blob })
               .order(created_at: :desc, id: :desc)
    @review_rating_summary = ReviewRatingSummaryPresenter.new(@reviews)
    @section = "observations"
    @can_read_reviews = true
    @can_view_purchase_history = policy(@supplier).view_purchase_history?
    @can_view_homologations = policy(@supplier).view_homologations?
    render "suppliers/show", status: :unprocessable_content
  end

  def edit
    authorize @review
  end

  def update
    authorize @review

    if @review.update(review_params)
      redirect_to_reviews("Review updated.")
    else
      render :edit, status: :unprocessable_content
    end
  end

  def destroy
    authorize @review
    @review.destroy!
    redirect_to_reviews("Review deleted.")
  end

  private

  def load_supplier
    @supplier = Supplier.find(params[:supplier_id])
    raise Pundit::NotAuthorizedError unless policy(@supplier).show?
  end

  def load_review
    @review = @supplier.reviews.find(params[:id])
  end

  def review_params
    params.expect(review: %i[comment rating])
  end

  def redirect_to_reviews(notice)
    return_path = url_from(params[:return_to]) if params[:return_to].present?
    redirect_to return_path || supplier_path(@supplier, section: "observations", anchor: "supplier-reviews"),
                notice: notice, status: :see_other
  end
end
