(() => {
  "use strict"

  const utils = globalThis.SagasuConnectUtils
  const transferUtils = globalThis.SagasuConnectTransferUtils
  const DESTINATION_PREFERENCE_KEY = "sagasu-connect-destination"
  let activeTab = null
  let operationInProgress = false

  const elements = {
    pageTitle: document.querySelector("#current-page-title"),
    hostname: document.querySelector("#current-hostname"),
    destinationIndicator: document.querySelector("#destination-indicator"),
    status: document.querySelector("#status"),
    criticalWarning: document.querySelector("#critical-warning"),
    captureOpenButton: document.querySelector("#capture-open-button"),
    captureDetails: document.querySelector("#capture-details"),
    tableCount: document.querySelector("#table-count"),
    rowCount: document.querySelector("#row-count"),
    characterCount: document.querySelector("#character-count"),
    compatibility: document.querySelector("#compatibility-message"),
    timestamp: document.querySelector("#capture-timestamp"),
    source: document.querySelector("#capture-source"),
    preview: document.querySelector("#capture-preview"),
    captureOnlyButton: document.querySelector("#capture-only-button"),
    clearButton: document.querySelector("#clear-button"),
    environment: document.querySelector("#environment"),
    openSagasuButton: document.querySelector("#open-sagasu-button")
  }

  function capturableUrl(url) {
    try {
      return ["http:", "https:"].includes(new URL(url).protocol)
    } catch {
      return false
    }
  }

  function setStatus(message = "", type = "") {
    elements.status.textContent = message
    elements.status.className = `status${type ? ` status--${type}` : ""}`
  }

  function showCriticalWarning(message = "") {
    elements.criticalWarning.textContent = message
    elements.criticalWarning.hidden = !message
  }

  function setControlsDisabled(disabled) {
    const unavailable = !activeTab || !capturableUrl(activeTab.url)
    elements.captureOpenButton.disabled = disabled || unavailable
    elements.captureOnlyButton.disabled = disabled || unavailable
    elements.clearButton.disabled = disabled || elements.captureDetails.hidden
    elements.environment.disabled = disabled
    elements.openSagasuButton.disabled = disabled
  }

  function captureErrorMessage(error) {
    const message = error?.message || String(error)
    if (message.includes("TABLE_TOO_LARGE")) return "This page contains an unusually large table and cannot be captured safely."
    if (message.includes("EMPTY_PAGE")) return "No meaningful visible page content was available to capture."
    if (message.includes("CAPTURE_TOO_LARGE")) return "This capture exceeds the 256 KiB temporary storage limit. Nothing was saved."
    if (message.includes("SMART_FILL_TOO_LARGE")) return "This complete capture exceeds Smart Fill’s 12,000-character limit. Review it in Capture details & settings."
    if (message.includes("FRESH_CAPTURE_REQUIRED")) return "The current page must be captured again before it can be transferred."
    if (message.includes("Cannot access") || message.includes("chrome://") || message.includes("The extensions gallery")) {
      return "Chrome does not allow capture on this browser page. Open an ordinary http or https webpage."
    }
    return "Sagasu Connect could not prepare this requirement. The capture remains available for manual recovery."
  }

  function captureRecord(capture, tab) {
    return {
      version: 1,
      tab_id: tab.id,
      source_url: capture.page_url,
      saved_at: Date.now(),
      capture
    }
  }

  async function saveCapture(record) {
    if (!utils.storageAssessment(record).fits) throw new Error("CAPTURE_TOO_LARGE")
    await chrome.storage.session.set({ [utils.captureStorageKey(record.tab_id)]: record })
  }

  function renderCapture(record) {
    const statistics = utils.captureStatistics(record.capture)
    const compatibility = utils.smartFillCompatibility(statistics.serializedText)
    const capturedAt = new Date(record.capture.captured_at)

    elements.captureDetails.hidden = false
    elements.tableCount.textContent = statistics.tableCount.toLocaleString()
    elements.rowCount.textContent = statistics.tableRowCount.toLocaleString()
    elements.characterCount.textContent = `${compatibility.characterCount.toLocaleString()} / ${compatibility.limit.toLocaleString()} characters`
    elements.compatibility.className = `compatibility compatibility--${compatibility.fits ? "ready" : "warning"}`
    elements.compatibility.textContent = compatibility.fits
      ? "Compatible with the current Smart Fill input limit."
      : "Preserved for review, but too large for automatic Smart Fill."
    elements.timestamp.textContent = Number.isNaN(capturedAt.getTime()) ? "Recently" : capturedAt.toLocaleString()
    elements.source.textContent = record.source_url
    elements.captureOnlyButton.textContent = "Capture again"
    utils.renderPreview(elements.preview, statistics.serializedText)
    if (!compatibility.fits) showCriticalWarning("Automatic transfer is unavailable because the capture exceeds Smart Fill’s 12,000-character limit.")
    setControlsDisabled(operationInProgress)
  }

  function resetCaptureDisplay() {
    elements.captureDetails.hidden = true
    elements.captureOnlyButton.textContent = "Capture for review"
    utils.renderPreview(elements.preview, "")
    setControlsDisabled(operationInProgress)
  }

  async function performFreshCapture() {
    const tabs = await chrome.tabs.query({ active: true, currentWindow: true })
    const tab = tabs[0]
    if (!tab || tab.id !== activeTab.id || !capturableUrl(tab.url)) throw new Error("ACTIVE_PAGE_CHANGED")

    const results = await chrome.scripting.executeScript({
      target: { tabId: tab.id },
      files: ["capture-utils.js", "capture.js"]
    })
    const capture = results?.[0]?.result
    if (!capture || utils.isCaptureEmpty(capture)) throw new Error("EMPTY_PAGE")

    const record = captureRecord(capture, tab)
    await saveCapture(record)
    renderCapture(record)
    return { record, tab }
  }

  async function captureForReview() {
    if (operationInProgress) return
    operationInProgress = true
    setControlsDisabled(true)
    showCriticalWarning("")
    setStatus("Capturing visible page content…")

    try {
      await performFreshCapture()
      setStatus("Capture ready for review.", "success")
    } catch (error) {
      showCriticalWarning(captureErrorMessage(error))
      setStatus("")
    } finally {
      operationInProgress = false
      setControlsDisabled(false)
    }
  }

  async function captureAndOpen() {
    if (operationInProgress) return
    operationInProgress = true
    setControlsDisabled(true)
    showCriticalWarning("")
    setStatus("Capturing the current requirement…")

    try {
      const { record, tab } = await performFreshCapture()
      const transfer = transferUtils.createTransfer({
        captureRecord: record,
        sourceTab: tab,
        environment: elements.environment.value
      })
      await chrome.storage.session.set({
        [transferUtils.transferStorageKey(transfer.id)]: transfer,
        [transferUtils.CURRENT_TRANSFER_KEY]: transfer.id
      })

      setStatus("Opening Sagasu for secure transfer…")
      const response = await chrome.runtime.sendMessage({ type: "START_TRANSFER", transfer_id: transfer.id })
      if (!response?.ok) throw new Error(response?.error || "TRANSFER_START_FAILED")
    } catch (error) {
      showCriticalWarning(captureErrorMessage(error))
      setStatus("")
    } finally {
      operationInProgress = false
      setControlsDisabled(false)
    }
  }

  async function clearCapture() {
    if (!activeTab) return
    await chrome.storage.session.remove(utils.captureStorageKey(activeTab.id))
    resetCaptureDisplay()
    showCriticalWarning("")
    setStatus("Capture cleared.")
  }

  async function loadStoredCapture() {
    const key = utils.captureStorageKey(activeTab.id)
    const stored = await chrome.storage.session.get(key)
    const record = stored[key]
    const state = utils.storedCaptureState(record, activeTab)

    if (state === "current") {
      renderCapture(record)
      return
    }
    if (state !== "missing") await chrome.storage.session.remove(key)
    resetCaptureDisplay()
    if (state === "expired") setStatus("The previous temporary capture expired. Capture the page again.")
    if (state === "url_mismatch") setStatus("This tab displays a different page. A fresh capture is required.")
  }

  function transferFailureMessage(transfer) {
    const messages = {
      authentication_required: "Sign in in the opened Sagasu tab. The transfer will continue only if that tab reaches the authorized new-project page.",
      unexpected_redirect: "Sagasu did not reach the authorized new-project page. Check your project-creation permission and try a fresh capture.",
      receiver_not_ready: "Sagasu’s Smart Fill receiver was unavailable. Open Sagasu manually and use the capture preview as a fallback.",
      form_not_empty: "The destination form already contains information, so Sagasu Connect did not overwrite it. Open a new project form and capture again.",
      destination_tab_closed: "The Sagasu destination tab was closed before accepting the transfer.",
      delivery_interrupted: "Delivery became uncertain, so Sagasu Connect will not repeat a potentially billable Smart Fill request automatically. Check the Sagasu tab before retrying."
    }
    return messages[transfer.last_error] || "The automatic transfer was not accepted. The original capture remains available for manual recovery."
  }

  async function loadTransferStatus() {
    const current = await chrome.storage.session.get(transferUtils.CURRENT_TRANSFER_KEY)
    const transferId = current[transferUtils.CURRENT_TRANSFER_KEY]
    if (!transferId) return

    const key = transferUtils.transferStorageKey(transferId)
    const stored = await chrome.storage.session.get(key)
    const transfer = stored[key]
    const state = transferUtils.transferState(transfer)

    if (state === "delivered") {
      setStatus("Sagasu accepted the captured text. Smart Fill continues in the project tab.", "success")
    } else if (state === "awaiting_authentication") {
      setStatus(transferFailureMessage({ last_error: "authentication_required" }))
    } else if (["failed", "delivery_unknown"].includes(state)) {
      showCriticalWarning(transferFailureMessage(transfer))
    } else if (["prepared", "waiting", "delivering"].includes(state)) {
      setStatus("Secure transfer is still in progress in the Sagasu tab.")
    }
  }

  async function clearExpiredRecords() {
    const stored = await chrome.storage.session.get(null)
    const now = Date.now()
    const removals = Object.entries(stored).filter(([key, value]) => {
      if (key.startsWith("sagasu-connect-capture:")) {
        return !Number.isFinite(value?.saved_at) || now - value.saved_at > utils.CAPTURE_EXPIRATION_MS
      }
      if (key.startsWith(transferUtils.TRANSFER_KEY_PREFIX)) {
        return ["expired", "invalid"].includes(transferUtils.transferState(value, now))
      }
      return false
    }).map(([key]) => key)
    if (removals.length > 0) await chrome.storage.session.remove(removals)
  }

  async function configureDestination() {
    const stored = await chrome.storage.session.get(DESTINATION_PREFERENCE_KEY)
    elements.environment.value = utils.destinationEnvironment(activeTab?.url, stored[DESTINATION_PREFERENCE_KEY])
    updateDestinationIndicator()
  }

  function updateDestinationIndicator() {
    elements.destinationIndicator.textContent = elements.environment.value === "production"
      ? "Production Sagasu"
      : "Development Sagasu"
  }

  async function initialize() {
    try {
      const tabs = await chrome.tabs.query({ active: true, currentWindow: true })
      activeTab = tabs[0]
      if (!activeTab) throw new Error("NO_ACTIVE_TAB")

      elements.pageTitle.textContent = activeTab.title || "Untitled webpage"
      try {
        elements.hostname.textContent = new URL(activeTab.url).hostname
      } catch {
        elements.hostname.textContent = "Unsupported browser page"
      }

      await clearExpiredRecords()
      await configureDestination()
      await loadStoredCapture()
      await loadTransferStatus()
      setControlsDisabled(false)

      if (!capturableUrl(activeTab.url)) {
        showCriticalWarning("Capture is unavailable on this browser page. Open an ordinary http or https webpage.")
      }
    } catch {
      elements.pageTitle.textContent = "No available active webpage"
      elements.hostname.textContent = "Open an http or https page"
      showCriticalWarning("Sagasu Connect could not inspect the active tab.")
      setControlsDisabled(true)
    }
  }

  elements.captureOpenButton.addEventListener("click", captureAndOpen)
  elements.captureOnlyButton.addEventListener("click", captureForReview)
  elements.clearButton.addEventListener("click", () => clearCapture().catch(() => {
    showCriticalWarning("The temporary capture could not be cleared.")
  }))
  elements.environment.addEventListener("change", () => {
    updateDestinationIndicator()
    chrome.storage.session.set({ [DESTINATION_PREFERENCE_KEY]: elements.environment.value }).catch(() => {
      showCriticalWarning("The destination preference could not be saved.")
    })
  })
  elements.openSagasuButton.addEventListener("click", () => {
    chrome.tabs.create({ url: utils.destinationUrl(elements.environment.value) })
  })

  initialize()
})()
