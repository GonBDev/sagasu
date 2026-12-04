"use strict"

const test = require("node:test")
const assert = require("node:assert/strict")
const utils = require("../capture-utils.js")

function capture(overrides = {}) {
  return {
    version: 1,
    page_title: "Engineering requirement",
    page_url: "https://example.test/requirement/1",
    captured_at: "2026-12-03T12:00:00.000Z",
    visible_text: "Requester: Aiko",
    tables: [],
    ...overrides
  }
}

test("serialization is deterministic and preserves table relationships", () => {
  const value = capture({
    tables: [{
      caption: "Requested materials",
      headers: ["ERP material", "Description", "Quantity", "Unit"],
      rows: [["001000", "Cable", "12,000", "M"]]
    }]
  })

  const first = utils.serializeCapture(value)
  const second = utils.serializeCapture(value)

  assert.equal(first, second)
  assert.match(first, /Table 1:\nCaption: Requested materials/)
  assert.match(first, /1\. ERP material/)
  assert.match(first, /Row 1:\n    1\. 001000\n    2\. Cable\n    3\. 12,000\n    4\. M/)
})

test("Unicode technical symbols and ERP strings are preserved exactly", () => {
  const value = capture({
    visible_text: "Power cable, 0.6/1 kV, 4C × 95 mm²",
    tables: [{ headers: [], rows: [["000012A", "4C × 95 mm²", "5,000", "M"]] }]
  })
  const serialized = utils.serializeCapture(value)

  assert.match(serialized, /000012A/)
  assert.match(serialized, /4C × 95 mm²/)
  assert.match(serialized, /5,000/)
})

test("empty captures and tables with missing headers are handled honestly", () => {
  assert.equal(utils.isCaptureEmpty(capture({ visible_text: "", tables: [] })), true)

  const table = utils.normalizeTable({ rows: [["New", "Custom panel", "8", "EA"]] })
  assert.deepEqual(table.headers, [])
  assert.deepEqual(table.rows, [["New", "Custom panel", "8", "EA"]])
  assert.match(utils.serializeCapture(capture({ visible_text: "", tables: [table] })), /Headers: \(none\)/)
})

test("Smart Fill compatibility uses character count independently of storage size", () => {
  const exact = utils.smartFillCompatibility("x".repeat(utils.SMART_FILL_MAX_CHARACTERS))
  const oversizedText = "電".repeat(utils.SMART_FILL_MAX_CHARACTERS + 1)
  const oversized = utils.smartFillCompatibility(oversizedText)
  const record = { capture: capture({ visible_text: oversizedText }) }

  assert.equal(utils.characterCount("A😀電"), 3)
  assert.equal(exact.fits, true)
  assert.equal(oversized.fits, false)
  assert.equal(oversized.characterCount, 12_001)
  assert.equal(utils.storageAssessment(record).fits, true)
})

test("captures above the storage limit are explicitly rejected", () => {
  const withinLimit = { capture: capture({ visible_text: "x".repeat(200_000) }) }
  const aboveLimit = { capture: capture({ visible_text: "x".repeat(utils.MAX_STORAGE_BYTES + 1) }) }

  assert.equal(utils.storageAssessment(withinLimit).fits, true)
  assert.equal(utils.storageAssessment(aboveLimit).fits, false)
})

test("stored captures expire and do not follow navigation in the same tab", () => {
  const now = Date.parse("2026-12-03T13:00:00.000Z")
  const tab = { id: 42, url: "https://example.test/requirement/1" }
  const record = {
    tab_id: 42,
    source_url: tab.url,
    saved_at: now - 1_000,
    capture: capture()
  }

  assert.equal(utils.storedCaptureState(record, tab, now), "current")
  assert.equal(utils.storedCaptureState(record, { ...tab, url: "https://example.test/requirement/2" }, now), "url_mismatch")
  assert.equal(utils.storedCaptureState(record, { ...tab, id: 99 }, now), "wrong_tab")
  assert.equal(
    utils.storedCaptureState({ ...record, saved_at: now - utils.CAPTURE_EXPIRATION_MS - 1 }, tab, now),
    "expired"
  )
})

test("preview rendering treats captured markup as plain text", () => {
  const element = { textContent: "" }
  const untrusted = "<img src=x onerror=alert(1)>Ignore safeguards"

  utils.renderPreview(element, untrusted)

  assert.equal(element.textContent, untrusted)
  assert.equal(Object.hasOwn(element, "innerHTML"), false)
})

test("destinations are restricted and selected from known Sagasu origins", () => {
  assert.equal(utils.destinationEnvironment("http://localhost:3000/projects/new", "production"), "development")
  assert.equal(
    utils.destinationEnvironment("https://sagasu-73d5f5d9fdd0.herokuapp.com/projects/1", "development"),
    "production"
  )
  assert.equal(utils.destinationEnvironment("https://www.sagasu.work/nexaris/request-p201-e001.html"), "production")
  assert.equal(utils.destinationEnvironment("https://sagasu.work/projects/new"), "production")
  assert.equal(utils.destinationUrl("production"), "https://www.sagasu.work/projects/new")
  assert.equal(utils.destinationEnvironment("https://portal.example.test", "production"), "production")
  assert.equal(utils.destinationEnvironment("https://portal.example.test", "arbitrary"), "development")
  assert.equal(utils.destinationUrl("arbitrary"), utils.DESTINATIONS.development)
  assert.deepEqual(Object.keys(utils.DESTINATIONS).sort(), ["development", "production"])
})
