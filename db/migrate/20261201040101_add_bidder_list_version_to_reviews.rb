class AddBidderListVersionToReviews < ActiveRecord::Migration[8.1]
  def up
    add_reference :reviews, :bidder_list_version, null: true, foreign_key: true

    execute <<~SQL.squish
      UPDATE reviews
      SET bidder_list_version_id = COALESCE(
        (
          SELECT bidder_list_versions.id
          FROM bidder_list_versions
          WHERE bidder_list_versions.project_id = reviews.project_id
            AND bidder_list_versions.created_at <= reviews.created_at
          ORDER BY bidder_list_versions.created_at DESC, bidder_list_versions.version_number DESC
          LIMIT 1
        ),
        (
          SELECT bidder_list_versions.id
          FROM bidder_list_versions
          WHERE bidder_list_versions.project_id = reviews.project_id
          ORDER BY bidder_list_versions.created_at ASC, bidder_list_versions.version_number ASC
          LIMIT 1
        )
      )
      WHERE reviews.project_id IS NOT NULL
    SQL
  end

  def down
    remove_reference :reviews, :bidder_list_version, foreign_key: true
  end
end
