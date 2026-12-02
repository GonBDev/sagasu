class AddRatingRangeConstraintToReviews < ActiveRecord::Migration[8.1]
  def change
    add_check_constraint :reviews,
                         "rating IS NULL OR rating BETWEEN 1 AND 5",
                         name: "reviews_rating_range"
  end
end
