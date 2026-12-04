require "test_helper"

class PagesControllerTest < ActionDispatch::IntegrationTest
  MATERIALS = [
    ["10002001", "Power cable, 0.6/1 kV, 4C × 95 mm²", "12,000", "M"],
    ["New", "Custom LV distribution panel, per Engineering drawings", "12", "EA"],
    ["10002002", "Power cable, 0.6/1 kV, 4C × 240 mm²", "5,000", "M"],
    ["11000006", "Low-voltage distribution board", "24", "EA"],
    ["New", "Power cable, 0.6/1 kV, 4C × 35 mm²", "2,000", "M"],
    ["New", "Custom outdoor LV distribution panel, IP66, per Engineering drawings", "8", "EA"],
    ["New", "Power cable, 0.6/1 kV, 4C × 70 mm²", "6,000", "M"],
    ["New", "Power cable, 0.6/1 kV, 4C × 150 mm²", "4,000", "M"]
  ].freeze

  test "case presentation sends the buyer to the Engineering Portal" do
    get case_scenario_path

    assert_response :success
    assert_select ".sagasu-case__email", text: /Engineering Team has published a new purchasing requirement/
    assert_select ".sagasu-case__email", text: /review the requirement in the Engineering Portal/
    assert_select ".sagasu-case__email", text: /material list is attached|Requester:|Approved budget:/, count: 0
    assert_select ".sagasu-case__slide--task .sagasu-case__materials", count: 0
    assert_select ".sagasu-case__portal", text: /NEXARIS.*P201-E001.*Published requirement/m
    assert_select "a[href='/nexaris/index.html'][target='_blank'][rel='noopener']", text: "Open Engineering Portal"
    assert_select "a[href=?]", projects_path, text: "Go to Projects"
  end

  test "task presentation tells the seven-slide experienced buyer story" do
    get task_presentation_path

    assert_response :success
    assert_select "main.sagasu-task"
    assert_select ".sagasu-case__slide", count: 7

    expected_slides = %w[welcome buyer responsibilities information challenge meet-sagasu task]
    assert_equal expected_slides, css_select(".sagasu-case__slide").map { |slide| slide["id"] }
    assert_equal expected_slides.map { |anchor| "##{anchor}" },
                 css_select(".sagasu-case__navigation a").map { |link| link["href"] }

    assert_select "#welcome", text: /Welcome to Sagasu.*Your AI purchasing agent/m
    assert_select "#buyer", text: /I'm a Buyer.*right purchasing decisions for my company/m
    assert_select "#responsibilities", text: /Reliable suppliers.*Competitive bidding.*Supplier diversity.*Compliance & transparency/m
    assert_select "#information", text: /SAP \/ ERP.*Engineering.*Supplier platform.*Open web.*My colleagues.*Compliance/m
    assert_select "#information", text: /Multiple systems\. One manual process\./
    assert_select "#challenge", text: /Manual & time-consuming.*same suppliers, again and again.*limited auditability/m
    assert_select "#meet-sagasu", text: /Connect organizational knowledge.*Discover and recommend suppliers.*Assist with compliance checks.*Create traceable bidder lists/m
    assert_select "#task .sagasu-case__email", text: /Please prioritize this requirement.*competitive bidder list/m
    assert_select "#task .sagasu-case__portal", text: /NEXARIS.*P201-E001.*Published requirement/m
    assert_select "a[href='/nexaris/index.html'][target='_blank'][rel='noopener']", text: "Open Engineering Portal"
    assert_select "a[href=?]", projects_path, text: "Go to Projects"
    assert_select ".sagasu-task", text: /first day|Welcome to the team|Where do I even start/i, count: 0
  end

  test "case presentation remains the original six-slide story" do
    get case_scenario_path

    assert_response :success
    assert_select ".sagasu-task", count: 0
    assert_select ".sagasu-case__slide", count: 6
    assert_equal %w[welcome first-day assignment challenge meet-sagasu task],
                 css_select(".sagasu-case__slide").map { |slide| slide["id"] }
    assert_select "#first-day", text: /My first day as a buyer.*Welcome to the team/m
    assert_select "#challenge", text: /Where do I even start/
  end

  test "Nexaris dashboard prioritizes Kagoshima and presents an enterprise workspace" do
    document = nexaris_document("index.html")
    first_requirement = document.at_css("table tbody tr:first-child")
    requirement_links = document.css("table tbody a").map { |link| link["href"] }

    assert_equal "featured-requirement", first_requirement["class"]
    assert_equal "request-p201-e001.html", first_requirement.at_css("a")["href"]
    assert_includes first_requirement.text.squish, "P201-E001"
    assert_includes first_requirement.text.squish, "Kagoshima Harbor Expansion"
    assert_includes first_requirement.text.squish, "USD 2,000,000"
    assert_includes first_requirement.text.squish, "Published"
    assert_equal %w[request-p201-e001.html request-1048.html request-1047.html],
                 requirement_links
    assert_includes document.at_css("header .demo").text.squish, "ENGINEERING WORKSPACE"
    assert_includes document.at_css("footer").text.squish, "Nexaris Industrial Group · Engineering Portal"
    assert_enterprise_portal_wording(document)
    assert_nexaris_relative_links_exist(document)
  end

  test "published requirement exposes exact metadata and material dataset" do
    document = nexaris_document("request-p201-e001.html")
    page_text = document.text.squish
    rows = document.css("table.materials tbody tr").map do |row|
      row.css("td").map { |cell| cell.text.squish }
    end
    headings = document.css("table.materials thead th").map { |heading| heading.text.squish }
    existing_erp_rows = rows.count { |row| row.first != "New" }
    new_material_rows = rows.count { |row| row.first == "New" }

    assert_includes page_text, "Kagoshima Harbor Expansion Electrical Infrastructure"
    assert_includes page_text, "P201-E001"
    assert_includes page_text, "Mr. Takeshi"
    assert_includes page_text, "Electrical Engineering"
    assert_includes page_text, "USD 2,000,000"
    assert_includes page_text, "Published"
    assert_equal %w[ERP\ MATERIAL MATERIAL\ DESCRIPTION QUANTITY UNIT], headings
    assert_equal MATERIALS, rows
    assert_equal 3, existing_erp_rows
    assert_equal 5, new_material_rows

    quantities_by_unit = rows.group_by(&:last).transform_values do |unit_rows|
      unit_rows.sum { |row| row.fetch(2).delete(",").to_i }
    end
    assert_equal({ "M" => 29_000, "EA" => 44 }, quantities_by_unit)
    assert_equal({ "M" => 5, "EA" => 3 }, rows.group_by(&:last).transform_values(&:count))
    assert_includes page_text, "This requirement has been published and is ready for purchasing review."
    assert_includes page_text, "Nexaris Industrial Group · Engineering Portal"
    assert_enterprise_portal_wording(document)
    assert_nexaris_relative_links_exist(document)
  end

  test "secondary requirements remain independent purchasing requirements" do
    first = nexaris_document("request-1047.html")
    second = nexaris_document("request-1048.html")

    assert_includes first.text, "Bench vise"
    assert_includes first.text, "Digital caliper"
    assert_includes second.text, "Stainless steel plate 304"
    assert_includes second.text, "Deep groove ball bearing"
    assert_not_includes first.text, "P201-E001"
    assert_not_includes second.text, "P201-E001"
    assert_equal "index.html", first.at_css("a")["href"]
    assert_equal "index.html", second.at_css("a.brand")["href"]
    assert_includes first.text, "Nexaris Industrial Group · Engineering Portal"
    assert_includes second.text, "Nexaris Industrial Group · Engineering Portal"
    assert_enterprise_portal_wording(first)
    assert_enterprise_portal_wording(second)
  end

  private

  def nexaris_document(filename)
    Nokogiri::HTML5(File.read(Rails.root.join("public/nexaris", filename)))
  end

  def assert_nexaris_relative_links_exist(document)
    document.css("a[href], link[href]").each do |element|
      href = element["href"]
      next if href.start_with?("#")

      relative_path = href.split("#", 2).first
      assert_not relative_path.start_with?("/"), "Expected a relative Nexaris link: #{href}"
      assert Rails.root.join("public/nexaris", relative_path).exist?, "Missing Nexaris link target: #{href}"
    end
  end

  def assert_enterprise_portal_wording(document)
    refute_match(/fictional|demo(?:nstration)?|sample|mock|test data|prototype|simulat/i, document.text)
  end
end
