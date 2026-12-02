class DemoReviewLoader
  def self.load!(rows, source_name: "seed-reviews.yml")
    new(rows, source_name:).load!
  end

  def initialize(rows, source_name:)
    @rows = rows
    @source_name = source_name
  end

  def load!
    counts = { rows: rows.size, created: 0, unchanged: 0 }

    Review.transaction do
      rows.each.with_index(1) { |row, number| load_row!(row, number, counts) }
    end

    counts
  end

  private

  attr_reader :rows, :source_name

  def load_row!(row, number, counts)
    location = "#{source_name}, review entry #{number}"
    raise ArgumentError, "#{location}: expected a mapping" unless row.is_a?(Hash)

    rating = row["rating"] if row.key?("rating")
    validate_rating!(rating, location)
    persist_review!(find_review!(row), row, rating, counts)
  rescue ActiveRecord::RecordInvalid, ActiveRecord::RecordNotFound, KeyError, TypeError => e
    raise ArgumentError, "#{location}: #{e.message}"
  end

  def persist_review!(review, row, rating, counts)
    return counts[:unchanged] += 1 unless review.new_record?

    assign_seed_attributes(review, row, rating)
    review.save!
    counts[:created] += 1
  end

  def find_review!(row)
    supplier = Supplier.find_by!(erp_vendor_id: row.fetch("supplier_erp_vendor_id"))
    user = User.find_by!(email: row.fetch("user_email"))
    Review.find_or_initialize_by(supplier:, user:, comment: row.fetch("comment"))
  end

  def assign_seed_attributes(review, row, rating)
    review.visibility = row.fetch("visibility")
    review.status = row.fetch("status")
    review.rating = rating
    review.created_at = Time.zone.parse(row.fetch("created_at"))
    review.updated_at = review.created_at
  end

  def validate_rating!(rating, location)
    return if rating.nil? || (rating.is_a?(Integer) && rating.between?(1, 5))

    raise ArgumentError, "#{location}: rating must be null or an integer from 1 to 5"
  end
end
