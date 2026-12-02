class ReviewRatingSummaryPresenter
  attr_reader :verified_count, :rated_verified_count, :unverified_count, :disputed_count

  def initialize(reviews)
    records = reviews.to_a
    verified = records.select(&:verified?)
    @rated_verified = verified.select { |review| review.rating.present? }
    @verified_count = verified.size
    @rated_verified_count = @rated_verified.size
    @unverified_count = records.count(&:unverified?)
    @disputed_count = records.count(&:disputed?)
  end

  def average
    return if rated_verified_count.zero?

    @average ||= @rated_verified.sum(&:rating).fdiv(rated_verified_count)
  end

  def label
    parts = []
    parts << rated_label if average
    parts << verified_label if verified_count.positive? && (!average || verified_count != rated_verified_count)
    parts << count_label(unverified_count, "unverified") if unverified_count.positive?
    parts << count_label(disputed_count, "disputed") if disputed_count.positive?
    parts.join(" · ").presence
  end

  private

  def rated_label
    format(
      "%<average>.1f/5 from %<count>d rated verified %<noun>s",
      average:, count: rated_verified_count, noun: "review".pluralize(rated_verified_count)
    )
  end

  def verified_label
    suffix = " total" if average
    "#{verified_count} verified #{'review'.pluralize(verified_count)}#{suffix}"
  end

  def count_label(count, status)
    "#{count} #{status} #{'review'.pluralize(count)}"
  end
end
