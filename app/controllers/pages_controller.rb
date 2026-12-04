class PagesController < ApplicationController
  skip_before_action :authenticate_user!, only: %i[home case task]

  def home
  end

  def case
  end

  def task
  end
end
