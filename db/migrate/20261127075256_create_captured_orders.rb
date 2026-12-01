class CreateCapturedOrders < ActiveRecord::Migration[8.1]
  def change
    create_table :captured_orders do |t|
      t.string :source_url
      t.string :page_title

      t.timestamps
    end
  end
end
