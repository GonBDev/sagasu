class PagesController < ApplicationController
  skip_before_action :authenticate_user!, only: %i[home case]

  def home
  end

  def case
  end
end
