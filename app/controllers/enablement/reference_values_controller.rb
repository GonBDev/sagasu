module Enablement
  class ReferenceValuesController < BaseController
    after_action :verify_authorized
    before_action :load_reference_list
    before_action :load_reference_value, only: %i[edit update promote demote move_up move_down]

    def new
      @reference_value = @reference_list.reference_values.build
      authorize @reference_value
    end

    def create
      @reference_value = @reference_list.reference_values.build(create_params)
      authorize @reference_value
      if @reference_value.save
        redirect_to enablement_reference_list_path(@reference_list), notice: "Reference value added.", status: :see_other
      else
        render :new, status: :unprocessable_content
      end
    end

    def edit
      authorize @reference_value
    end

    def update
      authorize @reference_value
      if @reference_value.update(update_params)
        redirect_to enablement_reference_list_path(@reference_list), notice: "Reference value updated.", status: :see_other
      else
        render :edit, status: :unprocessable_content
      end
    end

    def promote
      reorder do
        @reference_value.update!(position: @reference_list.reference_values.preferred.maximum(:position).to_i + 1)
      end
    end

    def demote
      reorder { @reference_value.update!(position: 0) }
    end

    def move_up
      reorder { swap_with(@reference_list.reference_values.preferred.where("position < ?", @reference_value.position).order(position: :desc).first) }
    end

    def move_down
      reorder { swap_with(@reference_list.reference_values.preferred.where("position > ?", @reference_value.position).order(:position).first) }
    end

    private

    def load_reference_list
      @reference_list = policy_scope(ReferenceList).find(params[:reference_list_id])
    end

    def load_reference_value
      @reference_value = @reference_list.reference_values.find(params[:id])
    end

    def create_params
      permitted = params.require(:reference_value).permit(:code, :label, :active, :aliases)
      permitted[:metadata] = { aliases: permitted.delete(:aliases).to_s.split(",").map(&:strip).reject(&:blank?) }
      permitted
    end

    def update_params
      permitted = params.require(:reference_value).permit(:label, :active, :aliases)
      if @reference_list.code == ReferenceList::UNITS_OF_MEASURE && permitted.key?(:aliases)
        permitted[:metadata] = @reference_value.metadata.merge(
          "aliases" => permitted.delete(:aliases).to_s.split(",").map(&:strip).reject(&:blank?)
        )
      else
        permitted.delete(:aliases)
      end
      permitted
    end

    def reorder
      authorize @reference_value, :reorder?
      @reference_list.with_lock { yield }
      redirect_to enablement_reference_list_path(@reference_list), notice: "Preferred order updated.", status: :see_other
    end

    def swap_with(other)
      return unless other

      current_position = @reference_value.position
      @reference_value.update!(position: other.position)
      other.update!(position: current_position)
    end
  end
end
