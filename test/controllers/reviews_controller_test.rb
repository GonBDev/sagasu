require "test_helper"

class ReviewsControllerTest < ActionDispatch::IntegrationTest # rubocop:disable Metrics/ClassLength
  include Devise::Test::IntegrationHelpers

  setup do
    @supplier = Supplier.create!(name: "Steel supplier")
    @author = account("author", :buyer)
    @public_review = @supplier.reviews.create!(user: @author, comment: "Delivered on schedule.")
    project = @author.projects.create!(title: "Steel RFQ")
    @restricted_review = @supplier.reviews.create!(user: @author, project: project,
                                                   visibility: :project, comment: "Restricted tender note.")
  end

  { buyer: %i[buyer], boss: %i[approver], manager: %i[approver viewer] }.each do |name, roles|
    test "#{name} can create and manage their own review only" do
      user = account(name, *roles)
      sign_in user

      post supplier_reviews_path(@supplier), params: { review: { comment: "Receiving confirmed delivery." } }
      assert_redirected_to supplier_path(@supplier, section: "observations", anchor: "supplier-reviews")
      review = @supplier.reviews.find_by!(user: user)

      patch supplier_review_path(@supplier, review), params: { review: { comment: "Updated delivery note." } }
      assert_redirected_to supplier_path(@supplier, section: "observations", anchor: "supplier-reviews")
      assert_equal "Updated delivery note.", review.reload.comment
      assert_review_changes_denied(@public_review)

      assert_difference "Review.count", -1 do
        delete supplier_review_path(@supplier, review)
      end
      assert_redirected_to supplier_path(@supplier, section: "observations", anchor: "supplier-reviews")
      assert_not Review.exists?(review.id)
    end
  end

  test "supplier page shows only visible reviews and the controls the buyer can use" do
    sign_in account("buyer", :buyer)
    get supplier_path(@supplier, section: "observations")
    assert_response :success
    assert_select "#review_#{@public_review.id}"
    assert_select "#review_#{@public_review.id} .supplier-observation__status--unverified", text: /Unverified/
    assert_select "#review_#{@restricted_review.id}", count: 0
    assert_select "form[action=?]", supplier_reviews_path(@supplier)
    assert_select "a[href=?]", edit_supplier_review_path(@supplier, @public_review), count: 0
    assert_select "form[action=?]", supplier_review_path(@supplier, @public_review), count: 0
  end

  test "review forms escape comments and accept only comment input" do
    buyer = account("buyer", :buyer)
    sign_in buyer
    post supplier_reviews_path(@supplier), params: { review: {
      comment: "<em>Confirmed</em> by receiving.", user_id: @author.id, supplier_id: 0,
      project_id: @restricted_review.project_id, visibility: "project", status: "verified", ai_usable: true, rating: 5
    } }
    review = @supplier.reviews.find_by!(user: buyer)
    assert review.visibility_organization?
    assert review.unverified?
    assert_not review.ai_usable?
    assert_nil review.project_id
    assert_nil review.rating

    follow_redirect!
    assert_select "#review_#{review.id}" do
      assert_select "p", text: "<em>Confirmed</em> by receiving."
      assert_select "em", count: 0
      assert_select "a[href=?]", edit_supplier_review_path(@supplier, review)
      assert_select "form[data-turbo-confirm][action=?]", supplier_review_path(@supplier, review)
    end

    get edit_supplier_review_path(@supplier, review)
    assert_response :success
    assert_select "textarea#review_comment", text: review.comment
    patch supplier_review_path(@supplier, review), params: { review: { comment: "Updated", user_id: @author.id } }
    assert_redirected_to supplier_path(@supplier, section: "observations", anchor: "supplier-reviews")
    assert_equal buyer, review.reload.user
  end

  test "author can read and edit their existing project-restricted review" do
    sign_in @author
    get supplier_path(@supplier, section: "observations")
    assert_select "#review_#{@restricted_review.id} a[href=?]", edit_supplier_review_path(@supplier, @restricted_review)

    patch supplier_review_path(@supplier, @restricted_review),
          params: { review: { comment: "Updated restricted note." } }
    assert_redirected_to supplier_path(@supplier, section: "observations", anchor: "supplier-reviews")
    assert @restricted_review.reload.visibility_project?
  end

  test "key user can read and permanently delete another author's restricted review" do
    sign_in account("moderator", :keyuser)
    get supplier_path(@supplier, section: "observations")
    assert_select "article#review_#{@restricted_review.id}"
    assert_select "form[action=?]", supplier_reviews_path(@supplier), count: 0
    assert_select "a[href=?]", edit_supplier_review_path(@supplier, @restricted_review), count: 0
    assert_select "form[action=?]", supplier_review_path(@supplier, @restricted_review)

    post supplier_reviews_path(@supplier), params: { review: { comment: "Blocked" } }
    assert_response :forbidden
    patch supplier_review_path(@supplier, @restricted_review), params: { review: { comment: "Blocked" } }
    assert_response :forbidden
    assert_difference "Review.count", -1 do
      delete supplier_review_path(@supplier, @restricted_review)
    end
    assert_redirected_to supplier_path(@supplier, section: "observations", anchor: "supplier-reviews")
  end

  test "auditor can view all reviews and review writes stay denied with overlapping grants" do
    user = account("auditor", :auditor, :buyer, :keyuser)
    own_review = @supplier.reviews.create!(user: user, comment: "Earlier buyer note.")
    sign_in user

    get supplier_path(@supplier, section: "observations")
    assert_select "#supplier-reviews article", count: 3
    assert_select "#review_#{@restricted_review.id}"
    assert_select "#supplier-reviews form", count: 0
    assert_select "#supplier-reviews .supplier-observation__actions", count: 0
    assert_review_creation_denied
    assert_review_changes_denied(own_review)
    assert_review_changes_denied(@restricted_review)
  end

  %i[base viewer admin].each do |role|
    test "#{role} without a review grant can open suppliers but cannot access reviews" do
      sign_in account(role, role)
      get supplier_path(@supplier)
      assert_response :success
      assert_select "#supplier-reviews", count: 0
      get supplier_path(@supplier, section: "observations")
      assert_response :forbidden
      assert_review_creation_denied
      assert_review_changes_denied(@public_review)
    end
  end

  test "buyer with key user grant can create and moderate" do
    sign_in account("buyer-moderator", :buyer, :keyuser)

    post supplier_reviews_path(@supplier), params: { review: { comment: "Buyer note." } }
    assert_redirected_to supplier_path(@supplier, section: "observations", anchor: "supplier-reviews")
    delete supplier_review_path(@supplier, @restricted_review)
    assert_redirected_to supplier_path(@supplier, section: "observations", anchor: "supplier-reviews")
    assert_not Review.exists?(@restricted_review.id)
  end

  test "blank comments show validation errors without changing reviews" do
    sign_in @author
    assert_no_difference "Review.count" do
      post supplier_reviews_path(@supplier), params: { review: { comment: " " } }
    end
    assert_response :unprocessable_content
    assert_select ".supplier-detail__composer .invalid-feedback", text: "Comment can't be blank"
    assert_select "#review_#{@public_review.id}"

    patch supplier_review_path(@supplier, @public_review), params: { review: { comment: "  " } }
    assert_response :unprocessable_content
    assert_select "textarea#review_comment"
    assert_select ".invalid-feedback", text: "Comment can't be blank"
    assert_equal "Delivered on schedule.", @public_review.reload.comment
  end

  test "review actions require the correct supplier even for the author" do
    sign_in @author
    other_supplier = Supplier.create!(name: "Other supplier")
    get supplier_path(other_supplier)
    assert_response :success

    get edit_supplier_review_path(other_supplier, @public_review)
    assert_response :not_found
    patch supplier_review_path(other_supplier, @public_review), params: { review: { comment: "Blocked" } }
    assert_response :not_found
    delete supplier_review_path(other_supplier, @public_review)
    assert_response :not_found
    assert_equal "Delivered on schedule.", @public_review.reload.comment
  end

  private

  def account(name, *roles)
    user = User.create!(name: name.to_s, email: "#{name}@example.test", password: "test-password")
    roles.each { |role| user.user_roles.create!(role: role) }
    user
  end

  def assert_review_creation_denied
    assert_no_difference "Review.count" do
      post supplier_reviews_path(@supplier), params: { review: { comment: "Blocked" } }
      assert_response :forbidden
    end
  end

  def assert_review_changes_denied(review)
    get edit_supplier_review_path(@supplier, review)
    assert_response :forbidden
    patch supplier_review_path(@supplier, review), params: { review: { comment: "Blocked" } }
    assert_response :forbidden
    delete supplier_review_path(@supplier, review)
    assert_response :forbidden
    assert_equal review.comment, review.reload.comment
  end
end
