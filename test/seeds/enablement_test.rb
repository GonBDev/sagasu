require "test_helper"
require "tempfile"
require Rails.root.join("db/seeds/enablement_loader")

class EnablementSeedTest < ActiveSupport::TestCase
  test "seed is complete idempotent and preserves existing configuration" do
    load Rails.root.join("db/seeds/enablement.rb")
    assert_equal 2, ReferenceList.count
    assert_equal 35, ReferenceValue.count
    assert_equal 28, ReferenceList.values_for("UNITS_OF_MEASURE").count

    usd = ReferenceList.find_by!(code: "CURRENCIES").reference_values.find_by!(code: "USD")
    usd.update!(label: "Configured Dollar", active: false, position: 9)
    load Rails.root.join("db/seeds/enablement.rb")

    assert_equal 35, ReferenceValue.count
    assert_equal ["Configured Dollar", false, 9], usd.reload.attributes.values_at("label", "active", "position")
  end

  test "seed rolls back the complete batch when one value is invalid" do
    yaml = <<~YAML
      reference_lists:
        - code: ROLLBACK_ONE
          name: First list
          values:
            - code: OK
              label: Valid value
        - code: ROLLBACK_TWO
          name: Second list
          values:
            - code: INVALID
    YAML

    Tempfile.create(["invalid-enablement", ".yml"]) do |file|
      file.write(yaml)
      file.flush
      assert_raises(KeyError) { EnablementLoader.load!(file.path) }
    end

    assert_not ReferenceList.exists?(code: %w[ROLLBACK_ONE ROLLBACK_TWO])
    assert_not ReferenceValue.exists?(code: "OK")
  end
end
