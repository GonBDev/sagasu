(() => {
  "use strict"

  const utils = globalThis.SagasuConnectUtils
  if (!utils) throw new Error("CAPTURE_UTILS_UNAVAILABLE")

  const MAX_TABLE_ROWS = 10_000
  const SKIPPED_TEXT_ELEMENTS = new Set([
    "SCRIPT", "STYLE", "NOSCRIPT", "TEMPLATE", "SVG", "CANVAS", "NAV", "FOOTER", "TABLE", "FORM",
    "INPUT", "SELECT", "TEXTAREA", "BUTTON"
  ])
  const BLOCK_ELEMENTS = new Set([
    "ADDRESS", "ARTICLE", "ASIDE", "BLOCKQUOTE", "DD", "DIV", "DL", "DT", "FIGCAPTION", "FIGURE",
    "H1", "H2", "H3", "H4", "H5", "H6", "HEADER", "HR", "LI", "MAIN", "OL", "P", "PRE", "SECTION", "UL"
  ])

  function isVisible(element) {
    if (!(element instanceof Element)) return true
    if (element.hidden || element.getAttribute("aria-hidden") === "true") return false

    const style = getComputedStyle(element)
    return style.display !== "none" && style.visibility !== "hidden" && style.visibility !== "collapse" && style.opacity !== "0"
  }

  function cleanedInlineText(value) {
    return value.replace(/[\t\f\v ]+/g, " ").replace(/ *\n */g, "\n").trim()
  }

  function elementText(element) {
    return cleanedInlineText(element.innerText || element.textContent || "")
  }

  function selectCaptureRoot() {
    const main = [...document.querySelectorAll("main")].find(isVisible)
    if (main) return main

    const visibleArticles = [...document.querySelectorAll("article")].filter(isVisible)
    if (visibleArticles.length === 1) {
      const articleLength = elementText(visibleArticles[0]).length
      const bodyLength = Math.max(elementText(document.body).length, 1)
      if (articleLength / bodyLength >= 0.6) return visibleArticles[0]
    }

    return document.body
  }

  function appendBreak(parts) {
    if (parts.at(-1) !== "\n") parts.push("\n")
  }

  function collectVisibleText(node, parts) {
    if (node.nodeType === Node.TEXT_NODE) {
      const text = cleanedInlineText(node.nodeValue || "")
      if (!text) return
      if (parts.length > 0 && parts.at(-1) !== "\n") parts.push(" ")
      parts.push(text)
      return
    }

    if (!(node instanceof Element) || !isVisible(node) || SKIPPED_TEXT_ELEMENTS.has(node.tagName)) return
    if (node.tagName === "BR") {
      appendBreak(parts)
      return
    }

    const block = BLOCK_ELEMENTS.has(node.tagName)
    if (block) appendBreak(parts)
    node.childNodes.forEach(child => collectVisibleText(child, parts))
    if (block) appendBreak(parts)
  }

  function extractVisibleText(root) {
    const parts = []
    collectVisibleText(root, parts)
    return parts.join("").split("\n").map(line => line.trim()).filter(Boolean).join("\n")
  }

  function visibleCells(row) {
    return [...row.children]
      .filter(cell => (cell.tagName === "TH" || cell.tagName === "TD") && isVisible(cell))
  }

  function extractTable(table) {
    const allRows = [...table.querySelectorAll("tr")].filter(row => row.closest("table") === table && isVisible(row))
    if (allRows.length > MAX_TABLE_ROWS) throw new Error("TABLE_TOO_LARGE")

    const captionElement = [...table.children].find(child => child.tagName === "CAPTION")
    const headerRows = table.tHead ? [...table.tHead.rows].filter(isVisible) : []
    let headerRow = headerRows.at(-1)
    let dataRows = allRows.filter(row => !headerRows.includes(row))

    if (!headerRow && dataRows.length > 0) {
      const firstCells = visibleCells(dataRows[0])
      if (firstCells.length > 0 && firstCells.every(cell => cell.tagName === "TH")) {
        headerRow = dataRows.shift()
      }
    }

    return utils.normalizeTable({
      caption: captionElement && isVisible(captionElement) ? elementText(captionElement) : "",
      headers: headerRow ? visibleCells(headerRow).map(elementText) : [],
      rows: dataRows.map(row => visibleCells(row).map(elementText)).filter(row => row.length > 0)
    })
  }

  const root = selectCaptureRoot()
  if (!root) throw new Error("EMPTY_PAGE")

  const capture = utils.normalizeCapture({
    version: utils.CAPTURE_VERSION,
    page_title: document.title.trim() || location.hostname,
    page_url: location.href,
    captured_at: new Date().toISOString(),
    visible_text: extractVisibleText(root),
    tables: [...root.querySelectorAll("table")].filter(isVisible).map(extractTable)
  })

  if (utils.isCaptureEmpty(capture)) throw new Error("EMPTY_PAGE")
  return capture
})()
