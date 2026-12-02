require "test_helper"

class SupplierPolicyTest < ActiveSupport::TestCase
  setup { @supplier = Supplier.new }

  test "base-only user can view suppliers but not historical datasets" do
    policy = SupplierPolicy.new(account(:base), @supplier)
    assert policy.show?
    assert_not policy.view_purchase_history?
    assert_not policy.view_purchase_prices?
    assert_not policy.view_homologations?
  end

  SupplierPolicy::HISTORICAL_DATA_ROLES.each do |role|
    test "#{role} can view each historical dataset" do
      policy = SupplierPolicy.new(account(role), @supplier)
      assert policy.view_purchase_history?
      assert policy.view_purchase_prices?
      assert policy.view_homologations?
    end
  end

  test "base does not revoke a historical data grant" do
    user = account(:base)
    user.user_roles.create!(role: :buyer)
    policy = SupplierPolicy.new(user, @supplier)
    assert policy.view_purchase_history?
    assert policy.view_purchase_prices?
    assert policy.view_homologations?
  end

  private

  def account(role)
    user = User.create!(email: "supplier-policy-#{role}-#{SecureRandom.hex(3)}@example.test", password: "test-password")
    user.user_roles.create!(role: role)
    user
  end
end
