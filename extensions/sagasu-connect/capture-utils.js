(function initializeSagasuConnectUtils(root, factory) {
  const api = factory()
  root.SagasuConnectUtils = api

  if (typeof module === "object" && module.exports) module.exports = api
})(globalThis, function buildSagasuConnectUtils() {
  "use strict"

  const CAPTURE_VERSION = 1
  const MAX_STORAGE_BYTES = 256 * 1024
  const SMART_FILL_MAX_CHARACTERS = 12_000
  const CAPTURE_EXPIRATION_MS = 30 * 60 * 1000
  const DESTINATIONS = Object.freeze({
    development: "http://localhost:3000/projects/new",
    production: "https://www.sagasu.work/projects/new"
  })
  const APPROVED_SAGASU_ORIGINS = Object.freeze({
    development: Object.freeze(["http://localhost:3000"]),
    production: Object.freeze([
      "https://www.sagasu.work",
      "https://sagasu.work",
      "https://sagasu-73d5f5d9fdd0.herokuapp.com"
    ])
  })

  function asText(value) {
    return typeof value === "string" ? value : value == null ? "" : String(value)
  }

  function normalizeTable(table = {}) {
    return {
      caption: asText(table.caption),
      headers: Array.isArray(table.headers) ? table.headers.map(asText) : [],
      rows: Array.isArray(table.rows)
        ? table.rows.map(row => Array.isArray(row) ? row.map(asText) : [])
        : []
    }
  }

  function normalizeCapture(capture = {}) {
    return {
      version: Number(capture.version) || CAPTURE_VERSION,
      page_title: asText(capture.page_title),
      page_url: asText(capture.page_url),
      captured_at: asText(capture.captured_at),
      visible_text: asText(capture.visible_text),
      tables: Array.isArray(capture.tables) ? capture.tables.map(normalizeTable) : []
    }
  }

  function serializeCapture(capture) {
    const normalized = normalizeCapture(capture)
    const lines = [
      `Page title: ${normalized.page_title}`,
      `Source URL: ${normalized.page_url}`,
      "",
      "Visible page content:",
      normalized.visible_text || "(No visible text captured)"
    ]

    normalized.tables.forEach((table, tableIndex) => {
      lines.push("", `Table ${tableIndex + 1}:`)
      if (table.caption) lines.push(`Caption: ${table.caption}`)

      if (table.headers.length > 0) {
        lines.push("Headers:")
        table.headers.forEach((header, columnIndex) => lines.push(`  ${columnIndex + 1}. ${header}`))
      } else {
        lines.push("Headers: (none)")
      }

      lines.push("Rows:")
      if (table.rows.length === 0) {
        lines.push("  (none)")
      } else {
        table.rows.forEach((row, rowIndex) => {
          lines.push(`  Row ${rowIndex + 1}:`)
          row.forEach((cell, columnIndex) => lines.push(`    ${columnIndex + 1}. ${cell}`))
        })
      }
    })

    return lines.join("\n")
  }

  function byteSize(value) {
    return new TextEncoder().encode(typeof value === "string" ? value : JSON.stringify(value)).length
  }

  function characterCount(value) {
    return Array.from(asText(value)).length
  }

  function smartFillCompatibility(serializedText) {
    const count = characterCount(serializedText)
    return {
      characterCount: count,
      limit: SMART_FILL_MAX_CHARACTERS,
      fits: count <= SMART_FILL_MAX_CHARACTERS
    }
  }

  function captureStatistics(capture) {
    const normalized = normalizeCapture(capture)
    const serializedText = serializeCapture(normalized)
    const tableRows = normalized.tables.reduce((total, table) => total + table.rows.length, 0)

    return {
      tableCount: normalized.tables.length,
      tableRowCount: tableRows,
      serializedText,
      serializedCharacters: characterCount(serializedText),
      fitsSmartFill: characterCount(serializedText) <= SMART_FILL_MAX_CHARACTERS
    }
  }

  function isCaptureEmpty(capture) {
    const normalized = normalizeCapture(capture)
    const hasTableContent = normalized.tables.some(table =>
      table.caption || table.headers.some(Boolean) || table.rows.some(row => row.some(Boolean))
    )
    return normalized.visible_text.trim() === "" && !hasTableContent
  }

  function storageAssessment(record) {
    const storageBytes = byteSize(record)
    return {
      storageBytes,
      limit: MAX_STORAGE_BYTES,
      fits: storageBytes <= MAX_STORAGE_BYTES
    }
  }

  function captureStorageKey(tabId) {
    return `sagasu-connect-capture:${tabId}`
  }

  function storedCaptureState(record, tab, now = Date.now()) {
    if (!record || !record.capture) return "missing"
    if (!tab || record.tab_id !== tab.id) return "wrong_tab"
    if (!Number.isFinite(record.saved_at) || now - record.saved_at > CAPTURE_EXPIRATION_MS) return "expired"
    if (record.source_url !== tab.url) return "url_mismatch"
    return "current"
  }

  function destinationEnvironment(pageUrl, existingPreference) {
    try {
      const origin = new URL(pageUrl).origin
      const matchedEnvironment = Object.entries(APPROVED_SAGASU_ORIGINS)
        .find(([, origins]) => origins.includes(origin))?.[0]
      if (matchedEnvironment) return matchedEnvironment
    } catch {
      // Fall through to a validated preference or the documented default.
    }

    return Object.hasOwn(DESTINATIONS, existingPreference) ? existingPreference : "development"
  }

  function destinationUrl(environment) {
    return DESTINATIONS[environment] || DESTINATIONS.development
  }

  function renderPreview(element, text) {
    element.textContent = asText(text)
  }

  return Object.freeze({
    CAPTURE_VERSION,
    MAX_STORAGE_BYTES,
    SMART_FILL_MAX_CHARACTERS,
    CAPTURE_EXPIRATION_MS,
    DESTINATIONS,
    APPROVED_SAGASU_ORIGINS,
    normalizeTable,
    normalizeCapture,
    serializeCapture,
    byteSize,
    characterCount,
    smartFillCompatibility,
    captureStatistics,
    isCaptureEmpty,
    storageAssessment,
    captureStorageKey,
    storedCaptureState,
    destinationEnvironment,
    destinationUrl,
    renderPreview
  })
})
