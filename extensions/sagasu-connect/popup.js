(() => {
  "use strict"

  const utils = globalThis.SagasuConnectUtils
  const DESTINATION_PREFERENCE_KEY = "sagasu-connect-destination"
  let activeTab = null
  let captureInProgress = false

  const elements = {
    pageTitle: document.querySelector("#current-page-title"),
    origin: document.querySelector("#current-origin"),
    availability: document.querySelector("#capture-availability"),
    status: document.querySelector("#status"),
    captureButton: document.querySelector("#capture-button"),
    result: document.querySelector("#capture-result"),
    resultTitle: document.querySelector("#capture-result-title"),
    tableCount: document.querySelector("#table-count"),
    rowCount: document.querySelector("#row-count"),
    characterCount: document.querySelector("#character-count"),
    compatibility: document.querySelector("#compatibility-message"),
    freshness: document.querySelector("#freshness-message"),
    preview: document.querySelector("#capture-preview"),
    captureAgainButton: document.querySelector("#capture-again-button"),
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

  function setCaptureControlsDisabled(disabled) {
    elements.captureButton.disabled = disabled || !activeTab || !capturableUrl(activeTab.url)
    elements.captureAgainButton.disabled = disabled
    elements.clearButton.disabled = disabled
  }

  function captureErrorMessage(error) {
    const message = error?.message || String(error)
    if (message.includes("TABLE_TOO_LARGE")) return "This page contains an unusually large table and cannot be captured safely."
    if (message.includes("EMPTY_PAGE")) return "No meaningful visible page content was available to capture."
    if (message.includes("CAPTURE_TOO_LARGE")) return "This capture exceeds the 256 KiB temporary storage limit. Nothing was saved."
    if (message.includes("STORAGE_FAILED")) return "Temporary extension storage is unavailable. The capture was not saved."
    if (message.includes("Cannot access") || message.includes("chrome://") || message.includes("The extensions gallery")) {
      return "Chrome does not allow capture on this browser page. Open an ordinary http or https webpage."
    }
    return "Sagasu Connect could not capture this page. Reload the page and try again."
  }

  function captureRecord(capture) {
    return {
      version: 1,
      tab_id: activeTab.id,
      source_url: capture.page_url,
      saved_at: Date.now(),
      capture
    }
  }

  async function saveCapture(record) {
    const assessment = utils.storageAssessment(record)
    if (!assessment.fits) throw new Error("CAPTURE_TOO_LARGE")

    try {
      await chrome.storage.session.set({ [utils.captureStorageKey(activeTab.id)]: record })
    } catch {
      throw new Error("STORAGE_FAILED")
    }
  }

  function renderCapture(record) {
    const statistics = utils.captureStatistics(record.capture)
    const compatibility = utils.smartFillCompatibility(statistics.serializedText)
    const capturedAt = new Date(record.capture.captured_at)

    elements.result.hidden = false
    elements.captureButton.hidden = true
    elements.resultTitle.textContent = record.capture.page_title || "Untitled webpage"
    elements.tableCount.textContent = statistics.tableCount.toLocaleString()
    elements.rowCount.textContent = statistics.tableRowCount.toLocaleString()
    elements.characterCount.textContent = `${compatibility.characterCount.toLocaleString()} / ${compatibility.limit.toLocaleString()} characters`
    elements.compatibility.className = `compatibility compatibility--${compatibility.fits ? "ready" : "warning"}`
    elements.compatibility.textContent = compatibility.fits
      ? "The serialized capture fits within the current Smart Fill input limit."
      : "The complete capture is preserved, but it exceeds the current Smart Fill input limit and is not ready for transfer."
    elements.freshness.textContent = `Captured ${Number.isNaN(capturedAt.getTime()) ? "recently" : capturedAt.toLocaleString()}. Recapture if this page changed without changing its URL.`
    utils.renderPreview(elements.preview, statistics.serializedText)
  }

  function resetCaptureDisplay() {
    elements.result.hidden = true
    elements.captureButton.hidden = false
    elements.resultTitle.textContent = ""
    utils.renderPreview(elements.preview, "")
  }

  async function clearStoredCapture(message = "Capture cleared.") {
    if (!activeTab) return
    await chrome.storage.session.remove(utils.captureStorageKey(activeTab.id))
    resetCaptureDisplay()
    setStatus(message)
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
    if (state === "url_mismatch") setStatus("This tab has navigated to a different page. Capture the current requirement again.")
  }

  async function clearExpiredCaptures() {
    const stored = await chrome.storage.session.get(null)
    const now = Date.now()
    const expiredKeys = Object.entries(stored).filter(([key, record]) => {
      if (!key.startsWith("sagasu-connect-capture:")) return false
      return !Number.isFinite(record?.saved_at) || now - record.saved_at > utils.CAPTURE_EXPIRATION_MS
    }).map(([key]) => key)

    if (expiredKeys.length > 0) await chrome.storage.session.remove(expiredKeys)
  }

  async function capturePage() {
    if (captureInProgress || !activeTab || !capturableUrl(activeTab.url)) return

    captureInProgress = true
    setCaptureControlsDisabled(true)
    setStatus("Capturing visible page content…")

    try {
      const results = await chrome.scripting.executeScript({
        target: { tabId: activeTab.id },
        files: ["capture-utils.js", "capture.js"]
      })
      const capture = results?.[0]?.result
      if (!capture || utils.isCaptureEmpty(capture)) throw new Error("EMPTY_PAGE")

      const record = captureRecord(capture)
      await saveCapture(record)
      renderCapture(record)
      setStatus("Requirement captured from the current webpage.", "success")
    } catch (error) {
      setStatus(captureErrorMessage(error), "error")
    } finally {
      captureInProgress = false
      setCaptureControlsDisabled(false)
    }
  }

  async function configureDestination() {
    const stored = await chrome.storage.session.get(DESTINATION_PREFERENCE_KEY)
    const environment = utils.destinationEnvironment(activeTab?.url, stored[DESTINATION_PREFERENCE_KEY])
    elements.environment.value = environment
  }

  async function initialize() {
    try {
      const tabs = await chrome.tabs.query({ active: true, currentWindow: true })
      activeTab = tabs[0]
      if (!activeTab) throw new Error("NO_ACTIVE_TAB")

      elements.pageTitle.textContent = activeTab.title || "Untitled webpage"
      try {
        elements.origin.textContent = new URL(activeTab.url).origin
      } catch {
        elements.origin.textContent = activeTab.url || "Unknown source"
      }

      const available = capturableUrl(activeTab.url)
      elements.availability.textContent = available ? "Ready for user-initiated capture" : "Capture is unavailable on this browser page"
      elements.availability.className = `availability availability--${available ? "ready" : "blocked"}`
      setCaptureControlsDisabled(false)
      try {
        await clearExpiredCaptures()
        await configureDestination()
        await loadStoredCapture()
      } catch {
        resetCaptureDisplay()
        setStatus("Temporary extension storage is unavailable. Captures cannot be saved right now.", "error")
      }
    } catch {
      elements.pageTitle.textContent = "No available active webpage"
      elements.availability.textContent = "Open an ordinary http or https webpage and try again."
      elements.availability.className = "availability availability--blocked"
      setCaptureControlsDisabled(true)
      setStatus("Sagasu Connect could not inspect the active tab.", "error")
    }
  }

  elements.captureButton.addEventListener("click", capturePage)
  elements.captureAgainButton.addEventListener("click", capturePage)
  elements.clearButton.addEventListener("click", () => clearStoredCapture().catch(() => {
    setStatus("The temporary capture could not be cleared.", "error")
  }))
  elements.environment.addEventListener("change", () => {
    chrome.storage.session.set({ [DESTINATION_PREFERENCE_KEY]: elements.environment.value }).catch(() => {
      setStatus("The destination preference could not be saved.", "error")
    })
  })
  elements.openSagasuButton.addEventListener("click", () => {
    chrome.tabs.create({ url: utils.destinationUrl(elements.environment.value) })
  })

  initialize()
})()
