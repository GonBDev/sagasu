class SettingsController < ApplicationController
  rescue_from Pundit::NotAuthorizedError, with: :settings_access_denied
  after_action :verify_authorized

  def show
    authorize ReferenceList, :index?
    @configuration_list_count = policy_scope(ReferenceList).count
  end

  private

  def settings_access_denied
    redirect_to root_path, alert: "You don't have access to Settings.", status: :see_other
  end
end
