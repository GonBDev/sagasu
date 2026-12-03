class ProjectsController < ApplicationController
  INDEX_PER_PAGE = 12
  after_action :verify_authorized, except: :index
  after_action :verify_policy_scoped, only: :index

  rescue_from Pundit::NotAuthorizedError, with: :project_access_denied
  before_action :load_project_for_edit, only: %i[edit update destroy]

  def new
    @project = current_user.projects.build
    authorize @project
  end

  def smart_fill
    authorize Project, :create?
    render json: { fields: ProjectSmartFill.new(params[:smart_fill_text]).call }
  rescue Pundit::NotAuthorizedError
    render json: { error: "You don’t have permission to create projects." }, status: :forbidden
  rescue ProjectSmartFill::InvalidInput => e
    render json: { error: e.message }, status: 422
  rescue ProjectSmartFill::InvalidResponse, RubyLLM::Error, RubyLLM::ConfigurationError, Faraday::Error, KeyError
    render json: { error: "Smart Fill couldn’t process the text. Try again or enter the details manually." },
           status: :service_unavailable
  end

  def create
    @project = current_user.projects.build(project_params)
    authorize @project
    @material_import_text = params[:materials_text].to_s
    @material_import = MaterialImport.parse(@material_import_text) if @material_import_text.present?

    return render(:new, status: :unprocessable_content) if @material_import&.errors&.any?

    saved = Project.transaction do
      next false unless @project.save

      @project.items.create!(@material_import.rows) if @material_import&.valid?
      true
    end

    if saved
      redirect_to project_path(@project), notice: "Draft supply project created.", status: :see_other
    else
      render :new, status: :unprocessable_content
    end
  rescue ActiveRecord::RecordInvalid => e
    @material_import.errors << e.record.errors.full_messages.to_sentence
    render :new, status: :unprocessable_content
  end

  def edit
    authorize @project
    render :new
  end

  def update
    saved = @project.with_lock do
      authorize @project
      @project.update(project_params)
    end

    if saved
      redirect_to project_path(@project), notice: "Project information updated.", status: :see_other
    else
      render :new, status: 422
    end
  end

  def show
    if request.path_parameters[:workspace_step] == "approval"
      @project = Project.find(params[:id])
      authorize @project, :approval_workspace?
      load_approval_workspace
    else
      @project = policy_scope(Project).find(params[:id])
      authorize @project
    end
    @item = @project.items.build
    @items = @project.items.order(:id)
    load_workflow_progress

    load_supplier_workspace if request.path_parameters[:workspace_step] == "suppliers"

    return unless params[:proposal_id].present? && policy(@project).manage_item_groups?

    run = AiRun.grouping.find_by!(
      id: params[:proposal_id], project: @project, user: current_user, status: "completed"
    )
    proposal_payload = JSON.parse(run.output)
    @proposed_groups = proposal_payload.is_a?(Array) ? proposal_payload : proposal_payload.fetch("groups")
    @proposal_id = run.id
  end

  def submit_approval
    @project = Project.find(params[:id])
    authorize @project, :submit_approval?

    alert = @project.with_lock do
      authorize @project, :submit_approval?
      next "This project already has a pending approval." if @project.approvals.pending.exists?

      latest = @project.bidder_list_versions.order(version_number: :desc).first
      if latest.nil? || latest.id.to_s != params[:bidder_list_version_id] ||
         latest.snapshot != BidderListSnapshot.for_project(@project)
        next "Save the current bidder list in Suppliers before submitting it."
      end

      approver = eligible_approvers.find_by(id: params[:approver_id])
      next "Choose a user with the Approver grant." unless approver

      approval = @project.approvals.create!(approver: approver, bidder_list_version: latest)
      @project.pending_approval!
      approval.notify_reviewer!
      nil
    end

    if alert
      redirect_to bidder_list_approval_project_path(@project), alert: alert, status: :see_other
    else
      redirect_to bidder_list_approval_project_path(@project), notice: "Bidder list submitted for approval.",
                                                               status: :see_other
    end
  end

  def create_approval_comment
    @project = Project.find(params[:id])
    saved = @project.with_lock do
      authorize @project, :comment_on_approval?
      supplier_id = approval_comment_supplier_id
      version = approval_comment_version
      @approval_comment = @project.reviews.build(
        supplier_id: supplier_id, user: current_user, visibility: :project, status: :unverified,
        ai_usable: false, comment: params.permit(:comment)[:comment],
        bidder_list_version: version
      )
      if version
        @approval_comment.save
      else
        @approval_comment.errors.add(:bidder_list_version, "must be saved before adding comments")
        false
      end
    end

    if saved
      redirect_options = { anchor: "approval-supplier-#{@approval_comment.supplier_id}" }
      if ActiveModel::Type::Boolean.new.cast(params[:supplier_details_expanded])
        redirect_options[:open_supplier_id] = @approval_comment.supplier_id
      end
      redirect_to bidder_list_approval_project_path(@project, **redirect_options),
                  notice: "Comment added.", status: :see_other
    else
      @items = @project.items.order(:id)
      load_approval_workspace
      render :show, status: :unprocessable_content
    end
  end

  def remove_approval_supplier
    @project = Project.find(params[:id])
    @project.with_lock do
      authorize @project, :remove_approval_supplier?
      draft_supplier_selections.where(supplier_id: params[:supplier_id]).update_all(selected: false,
                                                                                    updated_at: Time.current)
    end

    redirect_to bidder_list_approval_project_path(@project, anchor: "review-and-comments-title"),
                notice: "Supplier removed from the draft. Save the revised bidder list in Suppliers.", status: :see_other
  end

  def index
    @query = params[:q].to_s.strip
    @status = params[:status].presence_in(Project.statuses.keys)
    projects = policy_scope(Project)

    if @query.present?
      term = Project.sanitize_sql_like(@query)
      projects = projects.where("title ILIKE ?", "%#{term}%")
    end

    @status_counts = projects.group(:status).count
    projects = projects.where(status: @status) if @status
    @total_count = projects.count
    @total_pages = [(@total_count.to_f / INDEX_PER_PAGE).ceil, 1].max
    @page = params[:page].to_i.clamp(1, @total_pages)
    @projects = projects.order(updated_at: :desc, id: :desc)
                        .offset((@page - 1) * INDEX_PER_PAGE).limit(INDEX_PER_PAGE).to_a
    load_index_card_counts
    load_index_workflow_progress
  end

  def destroy
    @project.with_lock do
      authorize @project
      @project.destroy!
    end

    redirect_to projects_path,
                notice: "Project was successfully deleted.",
                status: :see_other
  rescue ActiveRecord::RecordNotDestroyed
    redirect_to edit_project_path(@project),
                alert: @project.errors.full_messages.to_sentence.presence ||
                       "Project could not be deleted.",
                status: :see_other
  rescue ActiveRecord::InvalidForeignKey
    redirect_to edit_project_path(@project),
                alert: "This project has dependent records and cannot be deleted.",
                status: :see_other
  end

  private

  def load_index_card_counts
    project_ids = @projects.map(&:id)
    items = Item.where(project_id: project_ids)
    @material_counts = items.group(:project_id).count
    @grouped_counts = items.where.not(item_group_id: nil).group(:project_id).count
    @group_counts = ItemGroup.where(project_id: project_ids).group(:project_id).count
    @selection_counts = GroupSupplier.joins(:item_group)
                                     .where(selected: true, item_groups: { project_id: project_ids })
                                     .group("item_groups.project_id").count
  end

  def load_index_workflow_progress
    project_ids = @projects.map(&:id)
    latest_versions = BidderListVersion.where(project_id: project_ids)
                                        .order(:project_id, :version_number).group_by(&:project_id)
                                        .transform_values(&:last)
    groups_by_project = ItemGroup.where(project_id: project_ids).order(:id).group_by(&:project_id)
    items_by_project = Item.where(project_id: project_ids).order(:id).group_by(&:project_id)
    group_ids = groups_by_project.values.flatten.map(&:id)
    selections = GroupSupplier.where(item_group_id: group_ids, selected: true)
                              .includes(:supplier).order(:id).group_by(&:item_group_id)

    @workflow_progress = @projects.to_h do |project|
      current_snapshot = BidderListSnapshot.build(
        project,
        groups: groups_by_project.fetch(project.id, []),
        items: items_by_project.fetch(project.id, []),
        selections: selections
      )
      progress = {
        materials: @material_counts.fetch(project.id, 0).positive? && @group_counts.fetch(project.id, 0).positive?,
        groups: @grouped_counts.fetch(project.id, 0) == @material_counts.fetch(project.id, 0),
        suppliers: latest_versions[project.id]&.snapshot == current_snapshot,
        approval: project.approved?
      }
      [project.id, progress]
    end
  end

  def load_project_for_edit
    # @project = current_user.projects.find(params[:id])
    @project = Project.find(params[:id]) # to allow the admin
  end

  def load_approval_workspace
    approvals = @project.approvals.includes(:approver, :bidder_list_version)
    full_access = policy(@project).show? || current_user.has_role?(:admin)
    if full_access
      @review_state = approvals.order(created_at: :desc, id: :desc).first
    else
      @review_state = approvals.where(approver: current_user).order(created_at: :desc, id: :desc).first
    end

    if full_access && (@project.draft? || @project.returned?)
      latest_saved_version = @project.bidder_list_versions.order(version_number: :desc).first
    end
    @bidder_list_summary_version = latest_saved_version || @review_state&.bidder_list_version

    can_submit = policy(@project).submit_approval?
    draft_snapshot = BidderListSnapshot.for_project(@project) if can_submit
    load_approval_supplier_cards(draft_snapshot)
    load_open_approval_supplier
    load_supplier_invitations if policy(@project).prepare_supplier_invitations?

    return unless can_submit

    @submission_version = latest_saved_version
    @submission_outdated = @submission_version && @submission_version.snapshot != draft_snapshot
    @eligible_approvers = eligible_approvers.order(:name, :email)
    @reporting_approver = @eligible_approvers.find { |approver| approver.id == current_user.reports_to_id }
  end

  def load_approval_supplier_cards(draft_snapshot)
    @can_remove_approval_supplier = policy(@project).remove_approval_supplier?
    @can_add_approval_comment = policy(@project).comment_on_approval? && approval_comment_version.present?
    saved_snapshot = @bidder_list_summary_version&.snapshot
    @saved_approval_suppliers = BidderListSnapshot.suppliers_by_id(saved_snapshot)
    @approval_suppliers = if @can_remove_approval_supplier
                            BidderListSnapshot.suppliers_by_id(draft_snapshot)
                          else
                            @saved_approval_suppliers
                          end

    @approval_comments = if policy(@project).read_approval_comments?
                           @project.reviews.visibility_project.where(supplier_id: @approval_suppliers.keys)
                                   .includes(user: { avatar_attachment: :blob }).order(:created_at, :id).group_by(&:supplier_id)
                         else
                           {}
                         end
    general_reviews = policy_scope(Review).where(supplier_id: @approval_suppliers.keys)
    @general_supplier_comments = general_reviews.where(project_id: nil)
                                                .or(general_reviews.where.not(project_id: @project.id))
                                                .includes(user: { avatar_attachment: :blob })
                                                .order(created_at: :desc, id: :desc).group_by(&:supplier_id)
  end

  def load_open_approval_supplier
    requested_id = Integer(params[:open_supplier_id], exception: false)
    @open_approval_supplier_id = requested_id if @approval_suppliers.key?(requested_id)
  end

  def approval_comment_supplier_id
    supplier_id = Integer(params[:supplier_id], exception: false)
    listed = if @project.pending_approval?
               approval = @project.approvals.order(created_at: :desc, id: :desc).first
               BidderListSnapshot.suppliers_by_id(approval.bidder_list_version.snapshot).key?(supplier_id)
             else
               draft_supplier_selections.exists?(supplier_id: supplier_id)
             end
    raise ActiveRecord::RecordNotFound unless listed

    Supplier.find(supplier_id).id
  end

  def approval_comment_version
    if @project.pending_approval?
      @project.approvals.order(created_at: :desc, id: :desc).first&.bidder_list_version
    else
      latest = @project.bidder_list_versions.order(version_number: :desc).first
      latest if latest&.snapshot == BidderListSnapshot.for_project(@project)
    end
  end

  def draft_supplier_selections
    GroupSupplier.where(item_group_id: @project.item_groups.select(:id), selected: true)
  end

  def load_supplier_invitations
    return unless @review_state&.approved? && @review_state.bidder_list_version

    @supplier_invitations = SupplierInvitations.new(@review_state.bidder_list_version).call
  rescue SupplierInvitations::TemplateError => e
    @supplier_invitation_error = e.message
  end

  def eligible_approvers
    User.where(id: UserRole.approver.select(:user_id)).where.not(id: [current_user.id, @project.user_id])
  end

  def load_supplier_workspace
    entries = GroupSupplier.where(item_group_id: @project.item_groups.select(:id))
                           .where("ai_suggested = ? OR selected = ?", true, true)
                           .includes(:supplier, :ai_run).order(:id).to_a
    active_entries = entries.reject(&:declined?)
    @supplier_suggestions_by_group = active_entries.select(&:ai_suggested?).group_by(&:item_group_id)
    @selected_suppliers_by_group = entries.select(&:selected?).group_by(&:item_group_id)
    @supplier_recommendation_evidence = SupplierRecommendationEvidenceResolver.new(
      active_entries.select(&:ai_suggested?), user: current_user
    ).call
    @bidder_list_unsaved = @latest_bidder_list_version.present? && !@bidder_list_saved

    return unless policy(@project).manage_item_groups? && params[:supplier_group_id].present?

    @supplier_search_group = @project.item_groups.find(params[:supplier_group_id])
    @supplier_query = params[:q].to_s.strip
    @supplier_search_results = Supplier.search_catalog(@supplier_query).limit(25) if @supplier_query.present?
  end

  def load_workflow_progress
    @latest_bidder_list_version = @project.bidder_list_versions.order(version_number: :desc).first
    @bidder_list_saved = @latest_bidder_list_version.present? &&
                         @latest_bidder_list_version.snapshot == BidderListSnapshot.for_project(@project)
  end

  def project_access_denied
    redirect_to root_path, alert: "You don't have access to that project action.",
                           status: :see_other
  end

  def project_params
    params.require(:project).permit(
      :title, :erp_rfq, :scope, :client_name, :client_area,
      :budget_amount, :budget_currency, :buyer_comment
    )
  end
end
