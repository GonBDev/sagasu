"use strict"

const test = require("node:test")
const assert = require("node:assert/strict")
const captureUtils = require("../capture-utils.js")
const transferUtils = require("../transfer-utils.js")

const NOW = Date.parse("2026-12-03T14:00:00.000Z")
const FIRST_ID = "123e4567-e89b-42d3-a456-426614174000"
const SECOND_ID = "123e4567-e89b-42d3-a456-426614174001"

function captureRecord(overrides = {}) {
  const sourceTab = { id: 17, url: "http://localhost:3000/nexaris/request.html" }
  return {
    version: 1,
    tab_id: sourceTab.id,
    source_url: sourceTab.url,
    saved_at: NOW,
    capture: {
      version: 1,
      page_title: "Requirement",
      page_url: sourceTab.url,
      captured_at: new Date(NOW).toISOString(),
      visible_text: "Engineering requirement",
      tables: [{ headers: ["ERP", "Material", "Quantity", "Unit"], rows: [["001", "Cable", "12", "M"]] }]
    },
    ...overrides
  }
}

function preparedTransfer(overrides = {}) {
  return {
    version: 1,
    id: FIRST_ID,
    source_tab_id: 17,
    source_url: "http://localhost:3000/nexaris/request.html",
    destination_environment: "development",
    destination_url: captureUtils.DESTINATIONS.development,
    destination_tab_id: null,
    created_at: NOW,
    expires_at: NOW + transferUtils.TRANSFER_EXPIRATION_MS,
    status: "prepared",
    delivery_attempts: 0,
    payload: "Captured text",
    last_error: null,
    ...overrides
  }
}

test("only exact approved origins and new-project paths are valid destinations", () => {
  assert.equal(transferUtils.validateDestination(captureUtils.DESTINATIONS.development).valid, true)
  assert.equal(transferUtils.validateDestination(captureUtils.DESTINATIONS.production).valid, true)
  assert.equal(transferUtils.approvedOrigin("https://www.sagasu.work/projects/new"), true)
  assert.equal(transferUtils.approvedOrigin("https://sagasu.work/users/sign_in"), true)
  assert.equal(transferUtils.approvedOrigin("https://sagasu-73d5f5d9fdd0.herokuapp.com/projects/new"), true)
  assert.equal(transferUtils.validateDestination("http://localhost:3000/projects/new?payload=x").valid, false)
  assert.equal(transferUtils.validateDestination("http://localhost:3000/projects/1").valid, false)
  assert.equal(transferUtils.validateDestination("https://example.test/projects/new").valid, false)
  assert.equal(transferUtils.approvedOrigin("https://example.test/projects/new"), false)
})

test("automatic handoff requires a fresh capture from the current source tab and URL", () => {
  const tab = { id: 17, url: "http://localhost:3000/nexaris/request.html" }
  const record = captureRecord()

  assert.equal(transferUtils.freshCaptureState(record, tab, NOW), "fresh")
  assert.equal(
    transferUtils.freshCaptureState({ ...record, saved_at: NOW - transferUtils.FRESH_CAPTURE_WINDOW_MS - 1 }, tab, NOW),
    "not_fresh"
  )
  assert.equal(transferUtils.freshCaptureState(record, { ...tab, url: "http://localhost:3000/nexaris/other.html" }, NOW), "url_mismatch")
  assert.throws(() => transferUtils.createTransfer({
    captureRecord: { ...record, saved_at: NOW - transferUtils.FRESH_CAPTURE_WINDOW_MS - 1 },
    sourceTab: tab,
    environment: "development",
    now: NOW,
    randomUUID: () => FIRST_ID
  }), /FRESH_CAPTURE_REQUIRED/)
})

test("pending transfers receive unique identifiers and preserve generic serialized content", () => {
  const tab = { id: 17, url: "http://localhost:3000/nexaris/request.html" }
  const first = transferUtils.createTransfer({
    captureRecord: captureRecord(), sourceTab: tab, environment: "development", now: NOW, randomUUID: () => FIRST_ID
  })
  const second = transferUtils.createTransfer({
    captureRecord: captureRecord(), sourceTab: tab, environment: "development", now: NOW, randomUUID: () => SECOND_ID
  })

  assert.notEqual(first.id, second.id)
  assert.match(first.payload, /Engineering requirement/)
  assert.match(first.payload, /001/)
  assert.equal(first.destination_tab_id, null)
  assert.equal(first.status, "prepared")
})

test("oversized Smart Fill input is rejected without changing capture storage rules", () => {
  const tab = { id: 17, url: "http://localhost:3000/nexaris/request.html" }
  const record = captureRecord({
    capture: { ...captureRecord().capture, visible_text: "x".repeat(captureUtils.SMART_FILL_MAX_CHARACTERS + 1) }
  })

  assert.equal(captureUtils.storageAssessment(record).fits, true)
  assert.throws(() => transferUtils.createTransfer({
    captureRecord: record, sourceTab: tab, environment: "development", now: NOW, randomUUID: () => FIRST_ID
  }), /SMART_FILL_TOO_LARGE/)
})

test("delivery is bound to the assigned destination tab", () => {
  const waiting = transferUtils.assignDestinationTab(preparedTransfer(), 88, NOW)

  assert.equal(waiting.destination_tab_id, 88)
  assert.equal(
    transferUtils.deliveryEligibility(waiting, 89, waiting.destination_url, NOW).reason,
    "wrong_tab"
  )
  assert.equal(
    transferUtils.deliveryEligibility(waiting, 88, "http://localhost:3000/projects/1", NOW).reason,
    "unexpected_destination"
  )
  assert.equal(transferUtils.deliveryEligibility(waiting, 88, waiting.destination_url, NOW).eligible, true)
})

test("authentication continuation is limited to the intended tab and approved origin", () => {
  const waiting = transferUtils.assignDestinationTab(preparedTransfer(), 88, NOW)
  const authenticationUrl = "http://localhost:3000/users/sign_in"
  const authenticating = transferUtils.markAwaitingAuthentication(waiting, 88, authenticationUrl, NOW)

  assert.equal(authenticating.status, "awaiting_authentication")
  assert.equal(transferUtils.authenticationUrl(authenticationUrl), true)
  assert.throws(() => transferUtils.markAwaitingAuthentication(waiting, 89, authenticationUrl, NOW), /WRONG_DESTINATION_TAB/)
  assert.throws(() => transferUtils.markAwaitingAuthentication(waiting, 88, "https://example.test/users/sign_in", NOW), /UNEXPECTED_DESTINATION/)
})

test("expired transfers cannot be delivered", () => {
  const waiting = transferUtils.assignDestinationTab(preparedTransfer(), 88, NOW)
  const afterExpiry = waiting.expires_at + 1

  assert.equal(transferUtils.transferState(waiting, afterExpiry), "expired")
  assert.equal(transferUtils.deliveryEligibility(waiting, 88, waiting.destination_url, afterExpiry).reason, "expired")
})

test("claiming delivery prevents repeated tab-load events from starting another request", () => {
  const waiting = transferUtils.assignDestinationTab(preparedTransfer(), 88, NOW)
  const claimed = transferUtils.claimDelivery(waiting, 88, waiting.destination_url, NOW + 1)

  assert.equal(claimed.status, "delivering")
  assert.equal(claimed.delivery_attempts, 1)
  assert.equal(transferUtils.deliveryEligibility(claimed, 88, claimed.destination_url, NOW + 2).reason, "wrong_status")
  assert.throws(() => transferUtils.claimDelivery(claimed, 88, claimed.destination_url, NOW + 2), /WRONG_STATUS/)
})

test("acknowledgement is one-time and immediately removes the transfer payload", () => {
  const waiting = transferUtils.assignDestinationTab(preparedTransfer(), 88, NOW)
  const claimed = transferUtils.claimDelivery(waiting, 88, waiting.destination_url, NOW + 1)
  const delivered = transferUtils.acknowledgeDelivery(claimed, FIRST_ID, NOW + 2)

  assert.equal(delivered.status, "delivered")
  assert.equal(Object.hasOwn(delivered, "payload"), false)
  assert.throws(() => transferUtils.acknowledgeDelivery(delivered, FIRST_ID, NOW + 3), /TRANSFER_NOT_DELIVERING/)
  assert.throws(() => transferUtils.acknowledgeDelivery(claimed, SECOND_ID, NOW + 3), /ACKNOWLEDGEMENT_MISMATCH/)
})

test("failed and uncertain delivery preserve recovery data without automatic retry", () => {
  const waiting = transferUtils.assignDestinationTab(preparedTransfer(), 88, NOW)
  const failed = transferUtils.failTransfer(waiting, "receiver_not_ready", NOW + 1)
  const claimed = transferUtils.claimDelivery(waiting, 88, waiting.destination_url, NOW + 1)
  const interrupted = transferUtils.recoverAfterWorkerRestart(claimed, NOW + 2)

  assert.equal(failed.status, "failed")
  assert.equal(failed.payload, "Captured text")
  assert.equal(interrupted.status, "delivery_unknown")
  assert.equal(interrupted.payload, "Captured text")
  assert.equal(transferUtils.deliveryEligibility(interrupted, 88, interrupted.destination_url, NOW + 3).reason, "wrong_status")
})
