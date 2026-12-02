require "test_helper"
require Rails.root.join("db/seeds/demo_project_loader")

class DemoProjectLoaderTest < ActiveSupport::TestCase
  setup do
    @buyer = User.create!(email: "seed-loader-buyer@example.test", password: "test-password")
    @project_rows = [{
      "slug" => "custom-electrical", "buyer_email" => @buyer.email, "erp_rfq" => "RFQ-SEED-1",
      "title" => "Custom electrical package", "scope" => "Test scope", "client_name" => "Client",
      "client_area" => "Electrical", "budget_amount" => 1000, "budget_currency" => "USD"
    }]
    @item_rows = [
      item_row("Custom panel", 12, "EA"),
      item_row("Marine cable", 2000, "M"),
      item_row("Custom MCC", 6, "EA")
    ]
  end

  test "keeps distinct null-code items and is idempotent" do
    first = load_seed
    second = load_seed
    project = @buyer.projects.find_by!(erp_rfq: "RFQ-SEED-1")

    assert_equal 3, project.items.where(erp_material: nil).count
    assert_equal ["Custom MCC", "Custom panel", "Marine cable"], project.items.order(:description).pluck(:description)
    assert_equal({ rows: 1, created: 1, unchanged: 0 }, first.fetch(:projects))
    assert_equal({ rows: 3, created: 3, unchanged: 0 }, first.fetch(:items))
    assert_equal({ rows: 1, created: 0, unchanged: 1 }, second.fetch(:projects))
    assert_equal({ rows: 3, created: 0, unchanged: 3 }, second.fetch(:items))
    assert_equal @buyer, project.user
  end

  test "rejects repeated non-null material codes before writing" do
    rows = [item_row("Cable A", 1, "M", "10002001"), item_row("Cable B", 2, "M", "10002001")]

    assert_no_difference ["Project.count", "Item.count"] do
      error = assert_raises(ArgumentError) do
        DemoProjectLoader.load!(project_rows: @project_rows, item_rows: rows)
      end
      assert_match(/duplicate ERP material "10002001"/, error.message)
    end
  end

  private

  def load_seed
    DemoProjectLoader.load!(project_rows: @project_rows, item_rows: @item_rows)
  end

  def item_row(description, quantity, unit, erp_material = nil)
    { "project_slug" => "custom-electrical", "erp_material" => erp_material,
      "description" => description, "quantity" => quantity, "unit_of_measure" => unit }
  end
end
