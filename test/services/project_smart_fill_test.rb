require "test_helper"

class ProjectSmartFillTest < ActiveSupport::TestCase
  FakeResponse = Data.define(:content)

  class FakeChat
    attr_reader :instructions

    def initialize(content)
      @content = content
    end

    def with_instructions(instructions)
      @instructions = instructions
      self
    end

    def with_schema(_schema)
      self
    end

    def ask(_text)
      FakeResponse.new(@content)
    end
  end

  setup do
    @list = ReferenceList.create!(code: "CURRENCIES", name: "Currencies")
    @list.reference_values.create!(code: "JPY", label: "Japanese Yen", position: 1)
    @list.reference_values.create!(code: "XPF", label: "CFP Franc", active: false)
  end

  test "builds currency instructions at runtime and validates the response" do
    chat = FakeChat.new({ "budget_currency" => "JPY" })
    with_fake_chat(chat) { assert_equal({ "budget_currency" => "JPY" }, ProjectSmartFill.new("Budget is JPY 50").call) }
    assert_includes chat.instructions, "Allowed budget currencies: JPY"
    assert_not_includes chat.instructions, "XPF"

    @list.reference_values.find_by!(code: "JPY").update!(active: false)
    chat = FakeChat.new({ "budget_currency" => "JPY" })
    with_fake_chat(chat) { assert_equal({}, ProjectSmartFill.new("Budget is JPY 50").call) }
  end

  test "accepts recognized material aliases and rejects unknown AI material units" do
    units = ReferenceList.create!(code: "UNITS_OF_MEASURE", name: "Units")
    units.reference_values.create!(code: "EA", label: "Each", metadata: { aliases: ["pcs"] })
    recognized = "001000;Bolts; 10; pcs\n;Custom panel;2;EA"
    chat = FakeChat.new({ "materials_text" => recognized })
    with_fake_chat(chat) { assert_equal({ "materials_text" => recognized }, ProjectSmartFill.new("10 pcs bolts").call) }
    assert_includes chat.instructions, "ERP material; description; quantity; unit"
    assert_includes chat.instructions, "Never invent, infer, copy from an adjacent row, or guess"

    unknown = "001000;Bolts; 10; cartons"
    chat = FakeChat.new({ "materials_text" => unknown })
    with_fake_chat(chat) { assert_equal({}, ProjectSmartFill.new("10 cartons bolts").call) }
  end

  private

  def with_fake_chat(chat)
    original = AiClient.method(:chat)
    AiClient.define_singleton_method(:chat) { chat }
    yield
  ensure
    AiClient.define_singleton_method(:chat, original)
  end
end
