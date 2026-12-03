class ItemGroup < ApplicationRecord
  belongs_to :project
  has_many :items
  has_many :group_suppliers, dependent: :destroy

  validates :title, presence: true

  def accepts_material_additions?
    group_suppliers.empty?
  end
end
