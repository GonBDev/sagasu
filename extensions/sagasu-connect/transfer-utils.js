(function initializeSagasuConnectTransferUtils(root, factory) {
  const captureUtils = root.SagasuConnectUtils ||
    (typeof require === "function" ? require("./capture-utils.js") : null)
  const api = factory(captureUtils)
  root.SagasuConnectTransferUtils = api

  if (typeof module === "object" && module.exports) module.exports = api
})(globalThis, function buildSagasuConnectTransferUtils(captureUtils) {
  "use strict"

  if (!captureUtils) throw new Error("CAPTURE_UTILS_UNAVAILABLE")

  const TRANSFER_VERSION = 1
  const TRANSFER_EXPIRATION_MS = 10 * 60 * 1000
  const FRESH_CAPTURE_WINDOW_MS = 30 * 1000
  const TRANSFER_KEY_PREFIX = "sagasu-connect-transfer:"
  const TRANSFER_TAB_KEY_PREFIX = "sagasu-connect-transfer-tab:"
  const CURRENT_TRANSFER_KEY = "sagasu-connect-current-transfer"
  const TRANSFER_ID_PATTERN = /^[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$/i
  const DELIVERABLE_STATUSES = new Set(["waiting", "awaiting_authentication"])

  function transferStorageKey(transferId) {
    return `${TRANSFER_KEY_PREFIX}${transferId}`
  }

  function transferTabStorageKey(tabId) {
    return `${TRANSFER_TAB_KEY_PREFIX}${tabId}`
  }

  function validateDestination(destinationUrl) {
    if (typeof destinationUrl !== "string") return { valid: false, reason: "invalid_destination" }

    const match = Object.entries(captureUtils.DESTINATIONS).find(([, approvedUrl]) => approvedUrl === destinationUrl)
    if (!match) return { valid: false, reason: "invalid_destination" }

    try {
      const parsed = new URL(destinationUrl)
      if (parsed.pathname !== "/projects/new" || parsed.search || parsed.hash) {
        return { valid: false, reason: "invalid_destination" }
      }
    } catch {
      return { valid: false, reason: "invalid_destination" }
    }

    return { valid: true, environment: match[0], url: match[1] }
  }

  function approvedOrigin(url) {
    try {
      const origin = new URL(url).origin
      return Object.values(captureUtils.DESTINATIONS).some(destination => new URL(destination).origin === origin)
    } catch {
      return false
    }
  }

  function authenticationUrl(url) {
    if (!approvedOrigin(url)) return false

    try {
      return new URL(url).pathname.startsWith("/users/sign_in")
    } catch {
      return false
    }
  }

  function transferId(randomUUID = () => crypto.randomUUID()) {
    const id = randomUUID()
    if (!TRANSFER_ID_PATTERN.test(id)) throw new Error("INVALID_TRANSFER_ID")
    return id
  }

  function freshCaptureState(captureRecord, sourceTab, now = Date.now()) {
    const state = captureUtils.storedCaptureState(captureRecord, sourceTab, now)
    if (state !== "current") return state
    if (now - captureRecord.saved_at > FRESH_CAPTURE_WINDOW_MS) return "not_fresh"
    return "fresh"
  }

  function createTransfer({ captureRecord, sourceTab, environment, now = Date.now(), randomUUID }) {
    if (freshCaptureState(captureRecord, sourceTab, now) !== "fresh") throw new Error("FRESH_CAPTURE_REQUIRED")

    const destinationUrl = captureUtils.destinationUrl(environment)
    const destination = validateDestination(destinationUrl)
    if (!destination.valid || destination.environment !== environment) throw new Error("INVALID_DESTINATION")

    const statistics = captureUtils.captureStatistics(captureRecord.capture)
    const compatibility = captureUtils.smartFillCompatibility(statistics.serializedText)
    if (!compatibility.fits) throw new Error("SMART_FILL_TOO_LARGE")

    return {
      version: TRANSFER_VERSION,
      id: transferId(randomUUID),
      source_tab_id: sourceTab.id,
      source_url: captureRecord.source_url,
      destination_environment: environment,
      destination_url: destination.url,
      destination_tab_id: null,
      created_at: now,
      expires_at: now + TRANSFER_EXPIRATION_MS,
      status: "prepared",
      delivery_attempts: 0,
      payload: statistics.serializedText,
      last_error: null
    }
  }

  function transferState(transfer, now = Date.now()) {
    if (!transfer || !TRANSFER_ID_PATTERN.test(transfer.id || "")) return "invalid"
    if (!Number.isFinite(transfer.expires_at) || now >= transfer.expires_at) return "expired"
    return transfer.status
  }

  function assignDestinationTab(transfer, tabId, now = Date.now()) {
    if (transferState(transfer, now) !== "prepared") throw new Error("TRANSFER_NOT_PREPARED")
    if (!Number.isInteger(tabId)) throw new Error("INVALID_DESTINATION_TAB")

    return {
      ...transfer,
      destination_tab_id: tabId,
      status: "waiting",
      opened_at: now
    }
  }

  function markAwaitingAuthentication(transfer, tabId, url, now = Date.now()) {
    if (transferState(transfer, now) === "expired") throw new Error("TRANSFER_EXPIRED")
    if (transfer.destination_tab_id !== tabId) throw new Error("WRONG_DESTINATION_TAB")
    if (!authenticationUrl(url)) throw new Error("UNEXPECTED_DESTINATION")

    return { ...transfer, status: "awaiting_authentication", last_error: "authentication_required" }
  }

  function deliveryEligibility(transfer, tabId, url, now = Date.now()) {
    const state = transferState(transfer, now)
    if (state === "expired") return { eligible: false, reason: "expired" }
    if (!DELIVERABLE_STATUSES.has(state)) return { eligible: false, reason: "wrong_status" }
    if (transfer.destination_tab_id !== tabId) return { eligible: false, reason: "wrong_tab" }
    if (!validateDestination(transfer.destination_url).valid || url !== transfer.destination_url) {
      return { eligible: false, reason: "unexpected_destination" }
    }
    if (typeof transfer.payload !== "string" || !captureUtils.smartFillCompatibility(transfer.payload).fits) {
      return { eligible: false, reason: "invalid_payload" }
    }
    return { eligible: true }
  }

  function claimDelivery(transfer, tabId, url, now = Date.now()) {
    const eligibility = deliveryEligibility(transfer, tabId, url, now)
    if (!eligibility.eligible) throw new Error(eligibility.reason.toUpperCase())

    return {
      ...transfer,
      status: "delivering",
      delivery_attempts: transfer.delivery_attempts + 1,
      delivery_started_at: now,
      last_error: null
    }
  }

  function acknowledgeDelivery(transfer, acceptedTransferId, now = Date.now()) {
    if (transferState(transfer, now) !== "delivering") throw new Error("TRANSFER_NOT_DELIVERING")
    if (transfer.id !== acceptedTransferId) throw new Error("TRANSFER_ACKNOWLEDGEMENT_MISMATCH")

    const acknowledged = {
      ...transfer,
      status: "delivered",
      accepted_at: now,
      last_error: null
    }
    delete acknowledged.payload
    return acknowledged
  }

  function failTransfer(transfer, reason, now = Date.now(), { uncertain = false } = {}) {
    if (transferState(transfer, now) === "delivered") return transfer

    return {
      ...transfer,
      status: uncertain ? "delivery_unknown" : "failed",
      failed_at: now,
      last_error: reason || "transfer_failed"
    }
  }

  function recoverAfterWorkerRestart(transfer, now = Date.now()) {
    if (transferState(transfer, now) === "delivering") {
      return failTransfer(transfer, "delivery_interrupted", now, { uncertain: true })
    }
    return transfer
  }

  return Object.freeze({
    TRANSFER_VERSION,
    TRANSFER_EXPIRATION_MS,
    FRESH_CAPTURE_WINDOW_MS,
    TRANSFER_KEY_PREFIX,
    TRANSFER_TAB_KEY_PREFIX,
    CURRENT_TRANSFER_KEY,
    transferStorageKey,
    transferTabStorageKey,
    validateDestination,
    approvedOrigin,
    authenticationUrl,
    transferId,
    freshCaptureState,
    createTransfer,
    transferState,
    assignDestinationTab,
    markAwaitingAuthentication,
    deliveryEligibility,
    claimDelivery,
    acknowledgeDelivery,
    failTransfer,
    recoverAfterWorkerRestart
  })
})
