module Enablement
  class ReferenceListsController < BaseController
    after_action :verify_authorized
    after_action :verify_policy_scoped, only: :index

    def index
      authorize ReferenceList
      @reference_lists = policy_scope(ReferenceList).includes(:reference_values).order(:name)
    end

    def show
      @reference_list = policy_scope(ReferenceList).find(params[:id])
      authorize @reference_list
      @query = params[:q].to_s.strip
      @status = params[:status].presence_in(%w[active inactive])
      @active_count = @reference_list.reference_values.active.count
      @inactive_count = @reference_list.reference_values.where(active: false).count
      values = @reference_list.reference_values
      if @query.present?
        term = ReferenceValue.sanitize_sql_like(@query)
        values = values.where("code ILIKE :term OR label ILIKE :term", term: "%#{term}%")
      end
      values = values.where(active: @status == "active") if @status
      @preferred_values = values.active.preferred.order(:position, :code)
      @standard_values = values.active.standard.order(:code)
      @inactive_values = values.where(active: false).order(:code)
    end
  end
end
