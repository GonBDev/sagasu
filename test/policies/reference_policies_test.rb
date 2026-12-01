require "test_helper"

class ReferencePoliciesTest < ActiveSupport::TestCase
  setup do
    @list = ReferenceList.create!(code: "CURRENCIES", name: "Currencies")
    @value = @list.reference_values.create!(code: "USD", label: "US Dollar")
  end

  test "keyuser and admin can maintain defined reference data" do
    %i[keyuser admin].each do |role|
      user = User.create!(email: "#{role}-reference@example.test", password: "test-password")
      user.user_roles.create!(role: role)
      assert ReferenceListPolicy.new(user, ReferenceList).index?
      assert ReferenceListPolicy.new(user, @list).show?
      assert ReferenceValuePolicy.new(user, @value).update?
    end
  end

  test "additive roles do not revoke keyuser access" do
    user = User.create!(email: "multi-reference@example.test", password: "test-password")
    user.user_roles.create!(role: :keyuser)
    user.user_roles.create!(role: :auditor)
    assert ReferenceValuePolicy.new(user, @value).update?
  end

  test "ordinary users cannot access or maintain reference data" do
    user = User.create!(email: "base-reference@example.test", password: "test-password")
    user.user_roles.create!(role: :base)
    assert_not ReferenceListPolicy.new(user, ReferenceList).index?
    assert_not ReferenceValuePolicy.new(user, @value).update?
  end
end
