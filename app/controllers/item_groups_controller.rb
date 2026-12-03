class ItemGroupsController < ApplicationController
  class UnsafeGrouping < StandardError; end

  after_action :verify_authorized

  before_action :load_project
  before_action :load_item_group, only: %i[update destroy suggest_suppliers shortlist_supplier]

  def shortlist_supplier
    selected = params[:selected]
    return head :bad_request unless %w[true false].include?(selected)

    @project.with_lock do
      authorize @project, :manage_item_groups?
      @item_group.lock!
      if selected == "true"
        supplier = Supplier.where(active: true).lock.find(params[:supplier_id])
        candidate = GroupSupplier.find_or_initialize_by(item_group: @item_group, supplier: supplier)
        candidate.source = :search if candidate.new_record?
        candidate.update!(selected: true)
      else
        candidate = GroupSupplier.find_by!(item_group: @item_group, supplier_id: params[:supplier_id])
        candidate.update!(selected: false)
      end
    end

    notice = selected == "true" ? "Supplier added to the draft bidder list." : "Supplier removed from the draft bidder list."
    search_query = params[:q].to_s.strip
    search_options = search_query.present? ? { supplier_group_id: @item_group.id, q: search_query } : {}
    respond_to do |format|
      format.turbo_stream { render turbo_stream: turbo_stream.refresh(request_id: nil, method: :morph, scroll: :preserve) }
      format.html { redirect_to bidder_list_suppliers_project_path(@project, **search_options), notice: notice, status: :see_other }
    end
  end

  def suggest_suppliers
    generate_supplier_suggestions([@item_group])
  end

  def suggest_suppliers_for_all
    generate_supplier_suggestions(@project.item_groups.where(id: @project.items.select(:item_group_id)).order(:id))
  end

  def propose
    proposal = ItemGrouper.new(@project).call
    run = @project.with_lock do
      authorize @project, :manage_item_groups?
      AiRun.create!(
        project: @project,
        user: current_user,
        kind: :grouping,
        model: proposal.fetch(:model),
        prompt: ItemGrouper::INSTRUCTIONS,
        output: JSON.generate({ groups: proposal.fetch(:groups), context_snapshot: proposal.fetch(:context_snapshot) }),
        status: "completed"
      )
    end
    redirect_to bidder_list_groups_project_path(@project, proposal_id: run.id), status: :see_other
  rescue ItemGrouper::NoMaterials, ItemGrouper::InvalidProposal => error
    redirect_to bidder_list_groups_project_path(@project), alert: error.message, status: :see_other
  rescue RubyLLM::Error, Faraday::Error
    redirect_to bidder_list_groups_project_path(@project), alert: "Could not generate groups. Please try again.", status: :see_other
  end

  def apply_proposal
    @project.with_lock do
      authorize @project, :manage_item_groups?
      run = AiRun.grouping.lock.find_by!(id: params[:proposal_id], project: @project, user: current_user)
      unless run.status == "completed"
        raise ItemGrouper::InvalidProposal, "This proposal is no longer available."
      end

      payload = grouping_payload(run)
      groups = payload.fetch("groups")
      item_ids = proposal_item_ids!(groups)
      locked_items = @project.items.order(:id).lock.to_a
      items = locked_items.select { |item| item.item_group_id.nil? }.index_by(&:id)
      unless items.keys.sort == item_ids.sort
        raise ItemGrouper::InvalidProposal, "The materials changed. Generate a new proposal."
      end

      existing_groups = validated_existing_targets!(groups, payload.fetch("context_snapshot"))
      groups.each do |proposal|
        target_id = proposal.fetch("existing_group_id", nil)
        group = if target_id
                  existing_groups.fetch(target_id)
                else
                  @project.item_groups.create!(title: proposal.fetch("title"), ai_reason: proposal.fetch("rationale"))
                end
        proposal.fetch("item_ids").each { |id| items.fetch(id).update!(item_group: group) }
      end
      run.update!(status: "applied")
    end

    redirect_to bidder_list_groups_project_path(@project), notice: "Suggested groups applied.", status: :see_other
  rescue ItemGrouper::InvalidProposal => error
    redirect_to bidder_list_groups_project_path(@project), alert: error.message, status: :see_other
  rescue ActiveRecord::RecordInvalid, ActiveRecord::RecordNotSaved
    redirect_to bidder_list_groups_project_path(@project), alert: "Could not apply the suggested groups.", status: :see_other
  end

  def consolidate
    notice = @project.with_lock do
      authorize @project, :manage_item_groups?
      items = @project.items.order(:id).lock.to_a
      raise UnsafeGrouping, "Add materials before creating a purchasing group." if items.empty?

      groups = @project.item_groups.order(:created_at, :id).lock.to_a
      next "All project materials are already in one purchasing group." if complete_single_group?(groups, items)

      unless groups.all?(&:accepts_material_additions?)
        raise UnsafeGrouping, "Materials cannot be consolidated while a group has supplier or bidder-list work."
      end

      target = groups.first || @project.item_groups.create!(
        title: @project.title,
        description: @project.scope.presence || "All project materials consolidated into a single sourcing package."
      )
      items.each { |item| item.update!(item_group: target) unless item.item_group_id == target.id }
      remove_redundant_groups!(groups.drop(1))
      "All project materials were consolidated into one purchasing group."
    end

    redirect_to bidder_list_groups_project_path(@project), notice:, status: :see_other
  rescue UnsafeGrouping => error
    redirect_to bidder_list_groups_project_path(@project), alert: error.message, status: :see_other
  rescue ActiveRecord::RecordInvalid, ActiveRecord::RecordNotSaved, ActiveRecord::RecordNotDestroyed
    redirect_to bidder_list_groups_project_path(@project), alert: "Could not consolidate the material groups.", status: :see_other
  end

  def create
    @item_group = @project.item_groups.build(item_group_params)
    saved = @project.with_lock do
      authorize @project, :manage_item_groups?
      @item_group.save
    end

    if saved
      redirect_to bidder_list_groups_project_path(@project), notice: "Group created.", status: :see_other
    else
      redirect_to bidder_list_groups_project_path(@project), alert: @item_group.errors.full_messages.to_sentence,
                                          status: :see_other
    end
  end

  def update
    saved = @project.with_lock do
      authorize @project, :manage_item_groups?
      @item_group.lock!
      @item_group.update(item_group_params)
    end

    if saved
      redirect_to bidder_list_groups_project_path(@project), notice: "Group renamed.", status: :see_other
    else
      redirect_to bidder_list_groups_project_path(@project), alert: @item_group.errors.full_messages.to_sentence,
                                          status: :see_other
    end
  end

  def destroy
    @project.with_lock do
      authorize @project, :manage_item_groups?
      @item_group.lock!
      @item_group.items.update_all(item_group_id: nil, updated_at: Time.current)
      @item_group.destroy!
    end

    redirect_to bidder_list_groups_project_path(@project), notice: "Group deleted. Its materials are now ungrouped.",
                                        status: :see_other
  rescue ActiveRecord::InvalidForeignKey, ActiveRecord::RecordNotDestroyed
    redirect_to bidder_list_groups_project_path(@project), alert: "This group could not be deleted.",
                                        status: :see_other
  end

  private

  def grouping_payload(run)
    parsed = JSON.parse(run.output)
    return { "groups" => parsed, "context_snapshot" => { "existing_groups" => [] } } if parsed.is_a?(Array)

    {
      "groups" => parsed.fetch("groups"),
      "context_snapshot" => parsed.fetch("context_snapshot", { "existing_groups" => [] })
    }
  rescue JSON::ParserError, KeyError, TypeError
    raise ItemGrouper::InvalidProposal, "This proposal is no longer available."
  end

  def proposal_item_ids!(groups)
    valid = groups.is_a?(Array) && groups.any? && groups.all? do |proposal|
      next false unless proposal.is_a?(Hash)

      target_id = proposal.fetch("existing_group_id", nil)
      proposal["title"].is_a?(String) && proposal["title"].present? &&
        proposal["rationale"].is_a?(String) && proposal["rationale"].present? &&
        (target_id.nil? || target_id.is_a?(Integer))
    end
    raise ItemGrouper::InvalidProposal, "The grouping proposal is invalid." unless valid

    valid_items = groups.all? do |proposal|
      proposal["item_ids"].is_a?(Array) && proposal["item_ids"].any? && proposal["item_ids"].all?(Integer)
    end
    raise ItemGrouper::InvalidProposal, "The grouping proposal is invalid." unless valid_items

    item_ids = groups.flat_map { |proposal| proposal.fetch("item_ids") }
    unless item_ids.uniq.size == item_ids.size
      raise ItemGrouper::InvalidProposal, "The grouping proposal is invalid."
    end

    item_ids
  end

  def validated_existing_targets!(groups, context_snapshot)
    target_ids = groups.filter_map { |proposal| proposal.fetch("existing_group_id", nil) }
    if target_ids.uniq.size != target_ids.size
      raise ItemGrouper::InvalidProposal, "The grouping proposal contains duplicate existing groups."
    end

    snapshot_rows = context_snapshot["existing_groups"] if context_snapshot.is_a?(Hash)
    unless snapshot_rows.is_a?(Array) && snapshot_rows.all? { |snapshot| snapshot.is_a?(Hash) }
      raise ItemGrouper::InvalidProposal, "The grouping proposal is invalid."
    end

    targets = @project.item_groups.where(id: target_ids).order(:id).lock.index_by(&:id)
    snapshot_ids = snapshot_rows.pluck("id")
    unless snapshot_ids.uniq.size == snapshot_ids.size && snapshot_ids.sort == target_ids.sort
      raise ItemGrouper::InvalidProposal, "The grouping proposal is invalid."
    end

    snapshots = snapshot_rows.index_by { |snapshot| snapshot["id"] }
    target_ids.each do |id|
      group = targets[id]
      snapshot = snapshots[id]
      unless group&.accepts_material_additions? && current_group_snapshot(group) == snapshot
        raise ItemGrouper::InvalidProposal, "The material groups changed. Generate a new proposal."
      end
    end
    targets
  end

  def current_group_snapshot(group)
    {
      "id" => group.id,
      "title" => group.title,
      "description" => group.description,
      "ai_reason" => group.ai_reason,
      "item_ids" => group.items.order(:id).pluck(:id)
    }
  end

  def complete_single_group?(groups, items)
    groups.one? && items.all? { |item| item.item_group_id == groups.first.id }
  end

  def remove_redundant_groups!(groups)
    groups.each do |group|
      unless group.items.reload.empty? && group.group_suppliers.reload.empty?
        raise UnsafeGrouping, "A material group changed during consolidation. Please try again."
      end
      group.destroy!
    end
  end

  def generate_supplier_suggestions(groups)
    if groups.empty?
      raise SupplierSuggester::NoMaterials, "Add materials to a group before suggesting suppliers."
    end

    results = groups.to_h { |group| [group, SupplierSuggester.new(group, user: current_user).call] }
    @project.with_lock do
      authorize @project, :manage_item_groups?
      supplier_ids = results.values.flat_map { |result| result.fetch(:suggestions).pluck("supplier_id") }.uniq.sort
      active_ids = Supplier.where(id: supplier_ids, active: true).order(:id).lock.pluck(:id)
      unless active_ids == supplier_ids
        raise SupplierSuggester::InvalidSuggestions, "The supplier directory changed. Generate suggestions again."
      end

      results.each { |group, result| save_supplier_suggestions(group, result) }
    end

    found = results.values.any? { |result| result.fetch(:suggestions).any? }
    notice = found ? "Supplier suggestions generated." : "No supported supplier matches were found."
    respond_to_supplier_suggestions(:notice, notice)
  rescue SupplierSuggester::NoMaterials, SupplierSuggester::NoCandidates, SupplierSuggester::InvalidSuggestions => error
    respond_to_supplier_suggestions(:alert, error.message)
  rescue RubyLLM::Error, Faraday::Error, ActiveRecord::RecordInvalid, ActiveRecord::RecordNotFound
    respond_to_supplier_suggestions(:alert, "Could not generate supplier suggestions. Please try again.")
  end

  def respond_to_supplier_suggestions(level, message)
    flash[level] = message
    respond_to do |format|
      format.turbo_stream { render turbo_stream: turbo_stream.refresh(request_id: nil, method: :morph, scroll: :preserve) }
      format.html { redirect_to bidder_list_suppliers_project_path(@project), status: :see_other }
    end
  end

  def save_supplier_suggestions(group, result)
    group.lock!
    suggestions = result.fetch(:suggestions)
    run = AiRun.create!(
      project: @project, user: current_user, kind: :supplier_suggestion, model: result.fetch(:model),
      prompt: SupplierSuggester::INSTRUCTIONS, output: JSON.generate(suggestions), status: "completed"
    )

    suggestions.each do |suggestion|
      candidate = GroupSupplier.find_or_initialize_by(item_group: group, supplier_id: suggestion.fetch("supplier_id"))
      candidate.source = :ai if candidate.new_record?
      candidate.update!(ai_run: run, ai_suggested: true, ai_reason: suggestion.fetch("reason"))
    end
  end

  def load_project
    @project = current_user.projects.find(params[:project_id])
    authorize @project, :manage_item_groups?
  end

  def load_item_group
    @item_group = @project.item_groups.find(params[:id])
  end

  def item_group_params
    params.require(:item_group).permit(:title)
  end
end
