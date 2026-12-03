class SupplierComparisonsController < ApplicationController
  after_action :verify_authorized

  before_action :load_project
  before_action :authorize_project_visibility
  before_action :load_item_group

  def show
    prepare_workspace
    render "item_groups/comparison"
  end

  def add
    authorize @project, :manage_item_groups?
    supplier = Supplier.where(active: true).find_by(id: params[:supplier_id])
    return respond_with_workspace(:alert, "Only active directory suppliers can be compared.") unless supplier

    candidate, created = add_candidate(supplier)
    if created
      respond_with_workspace(:notice, "#{supplier.name} added as a comparison candidate.")
    else
      respond_with_workspace(:alert, "#{candidate.supplier.name} is already recorded for this group.")
    end
  end

  def promote
    authorize @project, :manage_item_groups?
    candidate = comparison_candidate
    unless candidate.supplier.active?
      return respond_with_workspace(:alert, "Inactive suppliers cannot be added to the bidder list.")
    end

    mutate_candidate(candidate, &:select_for_comparison!)
    respond_with_workspace(:notice, "#{candidate.supplier.name} added to the draft bidder list.")
  end

  def decline
    authorize @project, :manage_item_groups?
    candidate = comparison_candidate
    return respond_with_workspace(:alert, "Only AI-suggested suppliers can be declined.") unless candidate.ai_suggested?

    mutate_candidate(candidate, &:decline_for_comparison!)
    respond_with_workspace(:notice, "#{candidate.supplier.name} declined and kept in the comparison.")
  end

  def reset
    authorize @project, :manage_item_groups?
    candidate = comparison_candidate
    mutate_candidate(candidate, &:reset_comparison_decision!)
    respond_with_workspace(:notice, "#{candidate.supplier.name} reset as a comparison candidate.")
  end

  def remove
    authorize @project, :manage_item_groups?
    candidate = comparison_candidate
    name = candidate.supplier.name
    result = mutate_candidate(candidate, &:remove_from_comparison!)
    message = if result == :declined
                "#{name} declined and removed from the active comparison. Existing feedback was preserved."
              else
                "#{name} removed from the comparison."
              end
    respond_with_workspace(:notice, message)
  end

  private

  def load_project
    @project = Project.find(params[:project_id])
  end

  def authorize_project_visibility
    authorize @project, :show?
  end

  def load_item_group
    @item_group = @project.item_groups.find(params[:id])
  end

  def add_candidate(supplier)
    candidate = nil
    created = false
    @project.with_lock do
      @item_group.lock!
      candidate = @item_group.group_suppliers.find_or_initialize_by(supplier: supplier)
      if candidate.new_record?
        created = true
        candidate.update!(source: :search, selected: false)
      end
    end
    [candidate, created]
  end

  def mutate_candidate(candidate)
    @project.with_lock do
      @item_group.lock!
      candidate.lock!
      yield candidate
    end
  end

  def comparison_candidate
    @item_group.group_suppliers.comparison_candidates.includes(:supplier).find(params[:group_supplier_id])
  end

  def prepare_workspace(message: nil, message_level: nil)
    @comparison = SupplierComparisonPresenter.new(@item_group, user: current_user)
    @can_edit_comparison = policy(@project).manage_item_groups?
    @comparison_query = params[:q].to_s.strip
    @comparison_search_results = comparison_search_results
    @comparison_recorded_supplier_ids = recorded_supplier_ids
    @comparison_message = message
    @comparison_message_level = message_level
  end

  def comparison_search_results
    return Supplier.none unless @can_edit_comparison && @comparison_query.present?

    Supplier.search_catalog(@comparison_query).order(:name).limit(15)
  end

  def recorded_supplier_ids
    return [] if @comparison_search_results.empty?

    @item_group.group_suppliers.where(supplier_id: @comparison_search_results.select(:id)).pluck(:supplier_id)
  end

  def respond_with_workspace(level, message)
    respond_to do |format|
      format.turbo_stream { render_workspace_stream(level, message) }
      format.html do
        path_options = params[:q].present? ? { q: params[:q].to_s.strip } : {}
        redirect_to comparison_project_item_group_path(@project, @item_group, **path_options),
                    flash: { level => message }, status: :see_other
      end
    end
  end

  def render_workspace_stream(level, message)
    @item_group.reload
    prepare_workspace(message: message, message_level: level)
    render turbo_stream: turbo_stream.replace(
      "supplier-comparison-workspace",
      partial: "item_groups/comparison_workspace",
      locals: workspace_locals
    )
  end

  def workspace_locals
    {
      project: @project, item_group: @item_group, comparison: @comparison,
      can_edit: @can_edit_comparison, query: @comparison_query,
      search_results: @comparison_search_results,
      recorded_supplier_ids: @comparison_recorded_supplier_ids,
      message: @comparison_message, message_level: @comparison_message_level
    }
  end
end
