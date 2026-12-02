require "test_helper"
require Rails.root.join("db/seeds/demo_review_loader")

class DemoReviewLoaderTest < ActiveSupport::TestCase
  setup do
    @supplier = Supplier.create!(name: "Seeded supplier", erp_vendor_id: "ERP-REVIEW-SEED")
    @user = User.create!(email: "seeded-reviewer@example.test", password: "test-password")
  end

  test "imports missing null and valid ratings" do
    rows = [row(comment: "Missing rating").except("rating"), row(comment: "Null rating", rating: nil)]
    rows.concat((1..5).map { |rating| row(comment: "Rated #{rating}", rating:) })

    result = DemoReviewLoader.load!(rows)

    assert_equal({ rows: 7, created: 7, unchanged: 0 }, result)
    assert_nil Review.find_by!(comment: "Missing rating").rating
    assert_nil Review.find_by!(comment: "Null rating").rating
    assert_equal [1, 2, 3, 4, 5], Review.where("comment LIKE 'Rated %'").order(:rating).pluck(:rating)
    assert Review.where("comment LIKE 'Rated %'").all?(&:verified?)
  end

  test "is idempotent and does not overwrite an existing rating" do
    original = row(comment: "Stable identity", rating: 4)
    assert_equal 1, DemoReviewLoader.load!([original]).fetch(:created)

    changed = original.merge("rating" => 2)
    result = DemoReviewLoader.load!([changed])

    assert_equal({ rows: 1, created: 0, unchanged: 1 }, result)
    assert_equal 4, Review.find_by!(comment: "Stable identity").rating
  end

  test "rejects invalid ratings transactionally with an actionable location" do
    [0, 6, -1, 2.5, "5", "excellent"].each do |rating|
      error = assert_raises(ArgumentError) do
        DemoReviewLoader.load!([row(comment: "Invalid #{rating}", rating:)])
      end
      assert_match(/seed-reviews\.yml, review entry 1: rating must be null or an integer from 1 to 5/, error.message)
    end

    assert_empty Review.where(supplier: @supplier)
  end

  private

  def row(comment:, rating: nil)
    {
      "supplier_erp_vendor_id" => @supplier.erp_vendor_id,
      "user_email" => @user.email,
      "comment" => comment,
      "visibility" => "organization",
      "status" => "verified",
      "created_at" => "2026-01-02T10:00:00Z",
      "rating" => rating
    }
  end
end
