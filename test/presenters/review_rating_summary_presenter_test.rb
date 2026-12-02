require "test_helper"

class ReviewRatingSummaryPresenterTest < ActiveSupport::TestCase
  setup do
    @user = User.create!(email: "rating-summary@example.test", password: "test-password")
    @supplier = Supplier.create!(name: "Rating summary supplier")
  end

  test "averages only rated verified reviews while preserving every status count" do
    reviews = [
      review("Verified five", :verified, 5),
      review("Verified four", :verified, 4),
      review("Verified unrated", :verified, nil),
      review("Unverified five", :unverified, 5),
      review("Disputed one", :disputed, 1)
    ]

    summary = ReviewRatingSummaryPresenter.new(reviews)

    assert_equal 3, summary.verified_count
    assert_equal 2, summary.rated_verified_count
    assert_equal 1, summary.unverified_count
    assert_equal 1, summary.disputed_count
    assert_equal 4.5, summary.average
    assert_equal "4.5/5 from 2 rated verified reviews · 3 verified reviews total · " \
                 "1 unverified review · 1 disputed review", summary.label
  end

  test "verified unrated observations have no artificial zero average" do
    summary = ReviewRatingSummaryPresenter.new([review("Written observation", :verified, nil)])

    assert_nil summary.average
    assert_equal "1 verified review", summary.label
  end

  test "empty collection has no summary or division by zero" do
    summary = ReviewRatingSummaryPresenter.new([])

    assert_nil summary.average
    assert_nil summary.label
  end

  private

  def review(comment, status, rating)
    Review.create!(user: @user, supplier: @supplier, comment:, status:, rating:)
  end
end
