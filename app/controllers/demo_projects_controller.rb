class DemoProjectsController < ApplicationController
  skip_before_action :authenticate_user!
  def index
    @projects = demo_projects
  end

  def show
    @project = demo_projects.find { |project| project["slug"] == params[:slug] }
    raise ActiveRecord::RecordNotFound unless @project
  end

  private

  def demo_projects
    @demo_projects ||= YAML.safe_load_file(Rails.root.join("config/demo_projects.yml"))
                           .fetch("projects")
  end
end
