class CapturedOrdersController < ApplicationController
  skip_before_action :authenticate_user!, only: :create
  skip_forgery_protection only: :create

  before_action :authenticate_extension!, only: :create

  MAX_FILE_SIZE = 10.megabytes

  def create
    screenshot = params[:screenshot]

    unless screenshot.respond_to?(:content_type)
      return render json: {
        error: "Screenshot is required"
      }, status: :unprocessable_entity
    end

    if screenshot.size.zero? || screenshot.size > MAX_FILE_SIZE
      return render json: {
        error: "Image must be between 1 byte and 10 MB"
      }, status: :unprocessable_entity
    end

    unless screenshot.content_type == "image/png"
      return render json: {
        error: "Only PNG images are accepted"
      }, status: :unprocessable_entity
    end

    source_url = params[:source_url].to_s

    unless source_url.match?(%r{\Ahttps?://})
      return render json: {
        error: "A valid source URL is required"
      }, status: :unprocessable_entity
    end

    captured_order = CapturedOrder.new(
      source_url: source_url,
      page_title: params[:page_title].to_s.truncate(255)
    )

    captured_order.screenshot.attach(screenshot)

    if captured_order.save
      render json: {
        success: true,
        id: captured_order.id,
        message: "Screenshot received by Sagasu"
      }, status: :created
    else
      render json: {
        errors: captured_order.errors.full_messages
      }, status: :unprocessable_entity
    end
  end

  private

  def authenticate_extension!
    expected_token = ENV["SAGASU_EXTENSION_TOKEN"].to_s
    received_token = request.headers["Authorization"].to_s

    received_token = received_token.delete_prefix("Bearer ")

    if expected_token.blank?
      return render json: {
        error: "Extension authentication is not configured"
      }, status: :service_unavailable
    end

    unless ActiveSupport::SecurityUtils.secure_compare(
      expected_token,
      received_token
    )
      render json: {
        error: "Unauthorized extension"
      }, status: :unauthorized
    end
  end
end
