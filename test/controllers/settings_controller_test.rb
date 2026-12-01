require "test_helper"

class SettingsControllerTest < ActionDispatch::IntegrationTest
  include Devise::Test::IntegrationHelpers

  setup do
    @user = User.create!(email: "settings-controller@example.test", password: "test-password")
    ReferenceList.create!(code: "CURRENCIES", name: "Currencies")
    ReferenceList.create!(code: "UNITS_OF_MEASURE", name: "Units of Measure")
  end

  test "keyuser sees the settings modules and active navigation" do
    @user.user_roles.create!(role: :keyuser)
    sign_in @user

    get settings_path

    assert_response :success
    assert_select "h1", text: "Settings"
    assert_select "a[href='#{enablement_root_path}']", text: /Open Enablement Center/
    assert_select ".settings-module-card__meta", text: /2 configuration lists/
    assert_select "a.nav-link[aria-current='page']", text: "Settings"
    assert_select ".settings-status--neutral", text: "Coming soon"
  end

  test "base user cannot access settings" do
    @user.user_roles.create!(role: :base)
    sign_in @user

    get settings_path

    assert_redirected_to root_path
    assert_equal "You don't have access to Settings.", flash[:alert]
  end
end
