require "test_helper"

class Users::RegistrationsControllerTest < ActionDispatch::IntegrationTest
  include Devise::Test::IntegrationHelpers # Sign in as the account requesting deletion.

  test "the profile form saves email, name, and avatar without a password" do
    user = User.create!(email: "avatar@example.test", password: "test-password")
    manager = User.create!(email: "profile-manager@example.test", password: "test-password", name: "Profile Manager")
    sign_in user

    get edit_user_registration_path
    assert_response :success
    assert_select "form#edit-account-profile" do
      assert_select 'input[name="user[name]"]'
      assert_select 'input[name="user[title]"]'
      assert_select 'select[name="user[reports_to_id]"]' do
        assert_select "option[value=?]", manager.id.to_s, text: manager.name
        assert_select "option[value=?]", user.id.to_s, count: 0
      end
      assert_select 'input[type="file"][name="user[avatar]"]'
      assert_select 'input[type="password"]', count: 0
      assert_select 'input[type="submit"][value="Save profile"]'
    end
    assert_select 'form#edit-account-password input[name="user[current_password]"][required]'

    put user_registration_path, params: {
      account_section: "profile",
      user: {
        name: "Akira Tanaka", title: "Senior Buyer", reports_to_id: manager.id,
        email: "updated-avatar@example.test", avatar: avatar_upload,
        password: "injected-password", password_confirmation: "injected-password"
      }
    }
    assert_response :redirect
    assert_equal "Akira Tanaka", user.reload.name
    assert_equal "Senior Buyer", user.title
    assert_equal manager, user.reports_to
    assert_equal "updated-avatar@example.test", user.email
    assert user.valid_password?("test-password")
    assert user.avatar.attached?
    first_blob_id = user.avatar.blob.id

    put user_registration_path, params: {
      account_section: "profile", user: { title: "", reports_to_id: "" }
    }
    assert_response :redirect
    assert_predicate user.reload.title, :blank?
    assert_nil user.reports_to_id

    put user_registration_path, params: {
      account_section: "profile", user: { avatar: avatar_upload }
    }
    assert_response :redirect
    refute_equal first_blob_id, user.reload.avatar.blob.id

    get edit_user_registration_path
    assert_response :success
    assert_select 'img[alt="Current profile photo"]'
    assert_select "#navbarDropdown img.sagasu-nav-avatar"
  end

  test "profile reporting fields reject invalid references and require authentication" do
    user = User.create!(email: "reporting-profile@example.test", password: "test-password", title: "Buyer")
    sign_in user

    put user_registration_path, params: {
      account_section: "profile", user: { title: "Changed", reports_to_id: -1 }
    }
    assert_response :unprocessable_entity
    assert_equal "Buyer", user.reload.title
    assert_nil user.reports_to_id

    sign_out user
    put user_registration_path, params: {
      account_section: "profile", user: { title: "Unauthorized change" }
    }
    assert_redirected_to new_user_session_path
    assert_equal "Buyer", user.reload.title
  end

  test "changing the password requires the correct current password" do
    user = User.create!(email: "avatar-password@example.test", password: "test-password")
    sign_in user

    put user_registration_path, params: {
      user: { password: "new-password", password_confirmation: "new-password", current_password: "wrong-password" }
    }

    assert_response :unprocessable_entity
    assert user.reload.valid_password?("test-password")

    put user_registration_path, params: {
      user: { password: "new-password", password_confirmation: "new-password", current_password: "test-password" }
    }

    assert_response :redirect
    assert user.reload.valid_password?("new-password")
  end

  test "account settings reject a non-image avatar" do
    user = User.create!(email: "avatar-invalid@example.test", password: "test-password")
    sign_in user
    upload = Rack::Test::UploadedFile.new(Rails.root.join("Gemfile"), "image/png", original_filename: "avatar.png")

    put user_registration_path, params: {
      account_section: "profile", user: { avatar: upload }
    }

    assert_response :unprocessable_entity
    assert_includes response.body, "must be a JPEG, PNG, or WebP image"
    refute user.reload.avatar.attached?
  end
  test "public signup grants only base and cannot create RFQs" do # Verify signup and RFQ authorization together.
    email = "base-signup@example.test" # Identify the account created by this test.
    password = "test-password" # Use a valid Devise password.
    assert_difference("User.count", 1) do # Verify signup succeeds.
      post user_registration_path, params: { # Submit directly to public signup.
        user: { email: email, password: password, password_confirmation: password, role: "admin" } # Try requesting a privileged role.
      } # Finish sending the signup request.
    end # Verify one account was created.
    user = User.find_by!(email: email) # Read the persisted signup account.
    assert_equal ["base"], user.user_roles.pluck(:role) # Verify BASE is the only grant.
    get new_project_path # Try to open the new RFQ form as the signed-in account.
    assert_redirected_to root_path # Verify the project policy denies access.
  end # Finish the signup regression test.
  test "the last admin cannot delete their account" do # Exercise account cancellation with one admin.
  admin = User.create!(email: "last-admin@example.test", password: "test-password") # Create the account requesting deletion.
  grant = admin.user_roles.create!(role: :admin) # Make this account the sole admin.
  sign_in admin # Authenticate as that account.

  delete user_registration_path # Submit Devise's account cancellation request.

  assert_redirected_to edit_user_registration_path # Verify the user returns to account settings.
  assert_equal "The last admin account cannot be deleted.", flash[:alert] # Verify the reason is shown.
  assert User.exists?(admin.id) # Verify the account survives.
  assert UserRole.exists?(grant.id) # Verify its admin grant survives.
  follow_redirect! # Open account settings using the same session.
  assert_response :success # Verify the admin is still signed in.
end # Finish checking the blocked deletion.

test "an admin can delete their account when another admin remains" do # Exercise successful admin account cancellation.
  admin = User.create!(email: "leaving-admin@example.test", password: "test-password") # Create the account requesting deletion.
  other_admin = User.create!(email: "remaining-admin@example.test", password: "test-password") # Create the account that will remain.
  grant = admin.user_roles.create!(role: :admin) # Grant admin access to the departing account.
  remaining_grant = other_admin.user_roles.create!(role: :admin) # Keep a second admin grant in place.
  sign_in admin # Authenticate as the departing admin.

  delete user_registration_path # Submit Devise's account cancellation request.

  assert_response :redirect # Verify Devise redirects after cancellation.
  refute User.exists?(admin.id) # Verify the departing account was deleted.
  refute UserRole.exists?(grant.id) # Verify its dependent grant was deleted.
  assert UserRole.exists?(remaining_grant.id) # Verify the other admin keeps access.
end # Finish checking the successful deletion.

  private

  def avatar_upload
    Rack::Test::UploadedFile.new(Rails.root.join("app/assets/images/mascot/success.webp"), "image/webp")
  end
end
