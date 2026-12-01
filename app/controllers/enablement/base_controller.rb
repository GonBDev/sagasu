module Enablement
  class BaseController < ApplicationController
    rescue_from Pundit::NotAuthorizedError, with: :enablement_access_denied

    private

    def enablement_access_denied
      redirect_to root_path, alert: "You don't have access to the Enablement Center.", status: :see_other
    end
  end
end
