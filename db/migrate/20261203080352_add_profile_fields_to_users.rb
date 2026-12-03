class AddProfileFieldsToUsers < ActiveRecord::Migration[8.1]
  def change
    add_column :users, :title, :string
    add_reference :users, :reports_to,
                  null: true, index: true,
                  foreign_key: { to_table: :users, on_delete: :nullify }
  end
end
