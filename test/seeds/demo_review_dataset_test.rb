require "test_helper"

class DemoReviewDatasetTest < ActiveSupport::TestCase
  setup do
    @reviews = YAML.safe_load_file(Rails.root.join("seed-reviews.yml")).fetch("reviews")
  end

  test "rating distribution matches the authoritative dataset" do
    ratings = @reviews.filter_map { |row| row["rating"] }

    assert_equal 224, ratings.size
    assert_equal 96, @reviews.size - ratings.size
    assert_equal({ 1 => 0, 2 => 49, 3 => 61, 4 => 82, 5 => 32 },
                 ratings.tally.reverse_merge((1..5).index_with(0)))
    assert(@reviews.all? { |row| row["rating"].nil? || row["rating"].in?(1..5) })
  end

  test "Demo Day supplier rating scenarios match the authoritative dataset" do
    assert_review_scenario("ERP-0151", verified: [5, 5, 4, 5, 4])
    assert_review_scenario("ERP-0152", verified: [2, 3, 2, 4, 3])
    assert_review_scenario("ERP-0153", verified: [])
    assert_review_scenario("ERP-0154", verified: [5, 4, 4], unverified: [nil])
    assert_review_scenario("ERP-0155", verified: [], unverified: [3])
    assert_review_scenario("ERP-0156", verified: [nil, nil, nil])
    assert_review_scenario("ERP-0157", verified: [nil, nil])
  end

  private

  def assert_review_scenario(supplier_id, verified:, unverified: [])
    records = @reviews.select { |row| row.fetch("supplier_erp_vendor_id") == supplier_id }
    verified_ratings = ratings_for(records, "verified")
    unverified_ratings = ratings_for(records, "unverified")

    assert_equal verified, verified_ratings
    assert_equal unverified, unverified_ratings
  end

  def ratings_for(records, status)
    records.select { |row| row.fetch("status") == status }.map { |row| row["rating"] }
  end
end
