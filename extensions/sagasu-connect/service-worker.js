"use strict"

importScripts("capture-utils.js", "transfer-utils.js")

const transferUtils = globalThis.SagasuConnectTransferUtils

async function storedTransfer(transferId) {
  const key = transferUtils.transferStorageKey(transferId)
  const stored = await chrome.storage.session.get(key)
  return stored[key]
}

async function saveTransfer(transfer) {
  await chrome.storage.session.set({
    [transferUtils.transferStorageKey(transfer.id)]: transfer,
    [transferUtils.CURRENT_TRANSFER_KEY]: transfer.id
  })
}

async function transferForDestinationTab(tabId) {
  const mappingKey = transferUtils.transferTabStorageKey(tabId)
  const stored = await chrome.storage.session.get(mappingKey)
  const transferId = stored[mappingKey]
  return transferId ? storedTransfer(transferId) : null
}

async function removeDestinationMapping(tabId) {
  await chrome.storage.session.remove(transferUtils.transferTabStorageKey(tabId))
}

async function failAndSave(transfer, reason, options = {}) {
  const failed = transferUtils.failTransfer(transfer, reason, Date.now(), options)
  await saveTransfer(failed)
  if (failed.destination_tab_id) await removeDestinationMapping(failed.destination_tab_id)
  return failed
}

async function acceptSmartFillTransfer(payload, transferId, maxCharacters) {
  const allowedOrigins = new Set([
    "http://localhost:3000",
    "https://www.sagasu.work",
    "https://sagasu.work",
    "https://sagasu-73d5f5d9fdd0.herokuapp.com"
  ])
  const idPattern = /^[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$/i

  if (!allowedOrigins.has(location.origin) || location.pathname !== "/projects/new" || location.search || location.hash) {
    return { accepted: false, reason: "unexpected_destination" }
  }
  if (typeof payload !== "string" || Array.from(payload).length > maxCharacters) {
    return { accepted: false, reason: "invalid_payload" }
  }
  if (!idPattern.test(transferId)) return { accepted: false, reason: "invalid_transfer_id" }

  const findReceiver = () => {
    const form = document.querySelector('form[data-sagasu-connect-receiver="true"]')
    return form?.dataset.sagasuConnectReady === "true" ? form : null
  }
  const receiver = findReceiver() || await new Promise(resolve => {
    const observer = new MutationObserver(() => {
      const form = findReceiver()
      if (!form) return

      observer.disconnect()
      clearTimeout(timeout)
      resolve(form)
    })
    const timeout = setTimeout(() => {
      observer.disconnect()
      resolve(null)
    }, 10_000)
    observer.observe(document.documentElement, { childList: true, subtree: true, attributes: true })
  })
  if (!receiver) return { accepted: false, reason: "receiver_not_ready" }

  if (receiver.dataset.sagasuConnectAcceptedTransferId === transferId) {
    return { accepted: true, transfer_id: transferId, duplicate: true }
  }
  if (receiver.dataset.sagasuConnectAcceptedTransferId) {
    return { accepted: false, reason: "receiver_already_used" }
  }

  const sourceInput = receiver.elements.namedItem("smart_fill_text")
  const projectForm = document.querySelector('form[data-smart-fill-target~="projectForm"]')
  if (!sourceInput || !projectForm) return { accepted: false, reason: "receiver_not_ready" }

  const populatedProjectInput = [...projectForm.elements].some(input => {
    if (!input.name || input.disabled || !input.name.match(/^(project\[|materials_text$)/)) return false
    if (["submit", "button", "hidden"].includes(input.type)) return false
    return typeof input.value === "string" && input.value.trim() !== ""
  })
  if (sourceInput.value.trim() || populatedProjectInput) {
    return { accepted: false, reason: "form_not_empty" }
  }

  receiver.dataset.sagasuConnectAcceptedTransferId = transferId
  sourceInput.value = payload
  sourceInput.dispatchEvent(new Event("input", { bubbles: true }))
  receiver.dispatchEvent(new CustomEvent("sagasu-connect:submit", { bubbles: true }))

  return { accepted: true, transfer_id: transferId, duplicate: false }
}

async function deliverTransfer(transfer, tabId, url) {
  let claimed
  try {
    claimed = transferUtils.claimDelivery(transfer, tabId, url)
    await saveTransfer(claimed)
  } catch (error) {
    await failAndSave(transfer, error.message.toLowerCase())
    return
  }

  try {
    const results = await chrome.scripting.executeScript({
      target: { tabId },
      func: acceptSmartFillTransfer,
      args: [claimed.payload, claimed.id, globalThis.SagasuConnectUtils.SMART_FILL_MAX_CHARACTERS]
    })
    const acknowledgement = results?.[0]?.result

    if (!acknowledgement?.accepted || acknowledgement.transfer_id !== claimed.id) {
      await failAndSave(claimed, acknowledgement?.reason || "receiver_rejected_transfer")
      return
    }

    const delivered = transferUtils.acknowledgeDelivery(claimed, acknowledgement.transfer_id)
    await saveTransfer(delivered)
    await removeDestinationMapping(tabId)
  } catch {
    await failAndSave(claimed, "delivery_interrupted", { uncertain: true })
  }
}

async function handleDestinationTab(tabId, url, loadComplete = false) {
  const transfer = await transferForDestinationTab(tabId)
  if (!transfer || transferUtils.transferState(transfer) === "expired") return

  if (transferUtils.authenticationUrl(url)) {
    const waiting = transferUtils.markAwaitingAuthentication(transfer, tabId, url)
    await saveTransfer(waiting)
    return
  }

  if (url === transfer.destination_url) {
    if (!loadComplete) return
    await deliverTransfer(transfer, tabId, url)
    return
  }

  if (loadComplete) await failAndSave(transfer, "unexpected_redirect")
}

async function startTransfer(transferId) {
  const transfer = await storedTransfer(transferId)
  if (transferUtils.transferState(transfer) !== "prepared") throw new Error("TRANSFER_NOT_PREPARED")

  let tab
  try {
    tab = await chrome.tabs.create({ url: transfer.destination_url })
    const waiting = transferUtils.assignDestinationTab(transfer, tab.id)
    await chrome.storage.session.set({
      [transferUtils.transferStorageKey(waiting.id)]: waiting,
      [transferUtils.transferTabStorageKey(tab.id)]: waiting.id,
      [transferUtils.CURRENT_TRANSFER_KEY]: waiting.id
    })
    if (tab.status === "complete" && tab.url) await handleDestinationTab(tab.id, tab.url, true)
    return { ok: true, destination_tab_id: tab.id }
  } catch (error) {
    await failAndSave(transfer, "destination_unavailable")
    throw error
  }
}

async function recoverTransfers() {
  const stored = await chrome.storage.session.get(null)
  const now = Date.now()
  const removals = []
  const updates = {}

  Object.entries(stored).forEach(([key, transfer]) => {
    if (!key.startsWith(transferUtils.TRANSFER_KEY_PREFIX)) return
    const state = transferUtils.transferState(transfer, now)
    if (state === "expired" || state === "invalid") {
      removals.push(key)
      if (transfer?.destination_tab_id) removals.push(transferUtils.transferTabStorageKey(transfer.destination_tab_id))
      return
    }
    if (state === "delivering") {
      const recovered = transferUtils.recoverAfterWorkerRestart(transfer, now)
      updates[key] = recovered
      if (transfer.destination_tab_id) removals.push(transferUtils.transferTabStorageKey(transfer.destination_tab_id))
    }
  })

  if (removals.length > 0) await chrome.storage.session.remove([...new Set(removals)])
  if (Object.keys(updates).length > 0) await chrome.storage.session.set(updates)
}

chrome.runtime.onMessage.addListener((message, _sender, sendResponse) => {
  if (message?.type !== "START_TRANSFER") return false

  startTransfer(message.transfer_id)
    .then(result => sendResponse(result))
    .catch(error => sendResponse({ ok: false, error: error.message }))
  return true
})

chrome.tabs.onUpdated.addListener((tabId, changeInfo, tab) => {
  const url = changeInfo.url || tab.url
  if (!url || (changeInfo.status !== "complete" && !changeInfo.url)) return
  handleDestinationTab(tabId, url, changeInfo.status === "complete").catch(() => {})
})

chrome.tabs.onRemoved.addListener(tabId => {
  transferForDestinationTab(tabId).then(transfer => {
    if (transfer) return failAndSave(transfer, "destination_tab_closed")
    return null
  }).catch(() => {})
})

recoverTransfers().catch(() => {})
