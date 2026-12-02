require "test_helper"

class ReviewTest < ActiveSupport::TestCase
  setup do
    @user = User.create!(email: "review-model@example.test", password: "test-password")
    @supplier = Supplier.create!(name: "Review model supplier")
  end

  test "rating is optional and accepts every integer from one to five" do
    assert build_review(rating: nil).valid?
    (1..5).each { |rating| assert build_review(rating:).valid?, "expected #{rating} to be valid" }
  end

  test "rating rejects out of range fractional and malformed values" do
    [0, 6, -1, 2.5, "2.5", "excellent"].each do |rating|
      review = build_review(rating:)
      assert_not review.valid?, "expected #{rating.inspect} to be invalid"
      assert review.errors[:rating].present?
    end
  end

  test "database constraint permits null and valid ratings" do
    assert build_review(rating: nil).save!
    assert build_review(rating: 5, comment: "Excellent experience").save!
  end

  test "database constraint rejects out of range ratings" do
    attributes = {
      user_id: @user.id,
      supplier_id: @supplier.id,
      comment: "Bypass model validation",
      rating: 0,
      created_at: Time.current,
      updated_at: Time.current
    }

    assert_raises(ActiveRecord::StatementInvalid) { Review.insert_all!([attributes]) }
  end

  test "changing verified comment returns the observation to unverified" do
    review = create_review(status: :verified, rating: 4)

    review.update!(comment: "Revised supplier experience")

    assert review.unverified?
  end

  test "adding changing and clearing a verified rating return the observation to unverified" do
    [[nil, 4], [4, 5], [4, nil]].each_with_index do |(original, replacement), index|
      review = create_review(comment: "Rating transition #{index}", status: :verified, rating: original)

      review.update!(rating: replacement)

      assert review.unverified?, "expected #{original.inspect} to #{replacement.inspect} to reset verification"
    end
  end

  test "unchanged saves and status-only verification preserve verified status" do
    review = create_review(status: :verified, rating: 4)
    review.update!(comment: review.comment, rating: review.rating)
    assert review.verified?

    unverified = create_review(comment: "Status-only verification", status: :unverified, rating: 3)
    unverified.update!(status: :verified)
    assert unverified.verified?
  end

  test "unverified and disputed observations preserve their status after content edits" do
    unverified = create_review(status: :unverified, rating: 3)
    disputed = create_review(comment: "Disputed observation", status: :disputed, rating: 2)

    unverified.update!(comment: "Updated unverified", rating: 4)
    disputed.update!(comment: "Updated disputed", rating: 1)

    assert unverified.unverified?
    assert disputed.disputed?
  end

  test "new verified observations keep their imported verification status" do
    review = create_review(status: :verified, rating: 5)

    assert review.verified?
  end

  private

  def build_review(rating:, comment: "Documented supplier experience")
    Review.new(user: @user, supplier: @supplier, comment:, rating:)
  end

  def create_review(status:, rating:, comment: "Documented supplier experience")
    Review.create!(user: @user, supplier: @supplier, comment:, status:, rating:)
  end
end
