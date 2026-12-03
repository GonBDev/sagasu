require "test_helper"

class UserTest < ActiveSupport::TestCase
  test "a user can report to another user" do
    manager = User.create!(email: "reporting-manager@example.test", password: "test-password")
    report = User.create!(email: "direct-report@example.test", password: "test-password", reports_to: manager)

    assert_equal manager, report.reports_to
    assert_includes manager.direct_reports, report
  end

  test "a user cannot report to themselves or create a reporting cycle" do
    manager = User.create!(email: "cycle-manager@example.test", password: "test-password")
    report = User.create!(email: "cycle-report@example.test", password: "test-password", reports_to: manager)

    manager.reports_to = manager
    assert_not manager.valid?
    assert_includes manager.errors[:reports_to], "must not create a reporting cycle"

    manager.reports_to = report
    assert_not manager.valid?
    assert_includes manager.errors[:reports_to], "must not create a reporting cycle"
  end

  test "a reporting relationship must reference an existing user" do
    user = User.new(email: "missing-manager@example.test", password: "test-password", reports_to_id: -1)

    assert_not user.valid?
    assert_includes user.errors[:reports_to], "can't be blank"
  end

  test "deleting a manager preserves direct reports" do
    manager = User.create!(email: "departing-manager@example.test", password: "test-password")
    report = User.create!(email: "preserved-report@example.test", password: "test-password", reports_to: manager)

    assert_difference "User.count", -1 do
      manager.destroy!
    end

    assert_nil report.reload.reports_to_id
  end
end
