require "test_helper"

class Enablement::ReferenceListsControllerTest < ActionDispatch::IntegrationTest
  include Devise::Test::IntegrationHelpers

  setup do
    @list = ReferenceList.create!(code: "CURRENCIES", name: "Currencies", description: "Budget currencies")
    @jpy = @list.reference_values.create!(code: "JPY", label: "Japanese Yen", position: 1)
    @usd = @list.reference_values.create!(code: "USD", label: "US Dollar", position: 2)
    @eur = @list.reference_values.create!(code: "EUR", label: "Euro")
    @xpf = @list.reference_values.create!(code: "XPF", label: "CFP Franc", active: false)
    @user = User.create!(email: "enablement-controller@example.test", password: "test-password")
  end

  test "admin can access and filters remain scoped to the selected list" do
    @user.user_roles.create!(role: :admin)
    sign_in @user

    get enablement_reference_list_path(@list), params: { q: "CFP", status: "inactive" }
    assert_response :success
    assert_select "tbody tr", count: 1
    assert_select "td", text: "XPF"
    assert_select "td", text: "JPY", count: 0
  end

  test "keyuser can browse create edit deactivate and reorder values" do
    @user.user_roles.create!(role: :keyuser)
    sign_in @user
    get enablement_root_path
    assert_response :success
    assert_select "h1", text: "Sagasu | Enablement Center"

    assert_difference -> { @list.reference_values.count }, 1 do
      post enablement_reference_list_reference_values_path(@list), params: {
        reference_value: { code: "PEN", label: "Peruvian Sol", active: "1", aliases: "soles, sol" }
      }
    end
    value = @list.reference_values.find_by!(code: "PEN")
    assert_equal %w[soles sol], value.aliases

    patch enablement_reference_list_reference_value_path(@list, value), params: {
      reference_value: { label: "Peruvian sol", active: "0", code: "HACKED" }
    }
    assert_equal ["PEN", "Peruvian sol", false], value.reload.attributes.values_at("code", "label", "active")

    patch enablement_reference_list_reference_value_path(@list, value), params: {
      reference_value: { label: "Peruvian sol", active: "1" }
    }
    assert value.reload.active?

    patch promote_enablement_reference_list_reference_value_path(@list, @eur)
    assert_operator @eur.reload.position, :>, 0
    patch move_up_enablement_reference_list_reference_value_path(@list, @usd)
    assert_equal 1, @usd.reload.position
  end

  test "unit aliases can be edited without exposing immutable codes" do
    units = ReferenceList.create!(code: "UNITS_OF_MEASURE", name: "Units")
    metre = units.reference_values.create!(code: "M", label: "Metre", metadata: { aliases: ["meter"] })
    @user.user_roles.create!(role: :admin)
    sign_in @user

    get edit_enablement_reference_list_reference_value_path(units, metre)
    assert_response :success
    assert_select "input[name='reference_value[aliases]'][value='meter']"
    assert_select "input[name='reference_value[code]']", count: 0

    patch enablement_reference_list_reference_value_path(units, metre), params: {
      reference_value: { label: "Metre", active: "1", aliases: "meter, metres" }
    }
    assert_equal ["meter", "metres"], metre.reload.aliases
  end

  test "base user cannot access enablement and deletion routes do not exist" do
    @user.user_roles.create!(role: :base)
    sign_in @user
    get enablement_root_path
    assert_redirected_to root_path
    assert_equal "You don't have access to the Enablement Center.", flash[:alert]
    delete enablement_reference_list_reference_value_path(@list, @jpy)
    assert_response :not_found
    assert ReferenceValue.exists?(@jpy.id)
  end


  test "reference list types cannot be created through policy or routes" do
    @user.user_roles.create!(role: :admin)
    assert_not ReferenceListPolicy.new(@user, ReferenceList.new(code: "OTHER", name: "Other")).create?
    sign_in @user
    post enablement_reference_lists_path, params: { reference_list: { code: "OTHER", name: "Other" } }
    assert_response :not_found
    assert_not ReferenceList.exists?(code: "OTHER")
  end
end
