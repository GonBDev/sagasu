# Sagasu Connect 0.1.0

Sagasu Connect is a Chrome Manifest V3 extension that captures visible purchasing requirements from an enterprise webpage. Phase 2 captures and previews information locally; it does **not** transfer data into Sagasu yet.

## Install locally

1. Start Sagasu and open `http://localhost:3000/nexaris/index.html`.
2. In Chrome or a compatible Chromium browser, open `chrome://extensions`.
3. Enable **Developer mode**.
4. Select **Load unpacked**.
5. Choose `extensions/sagasu-connect` from this repository.
6. Pin **Sagasu Connect** to the browser toolbar.
7. Open `http://localhost:3000/nexaris/request-p201-e001.html`.
8. Activate Sagasu Connect and select **Capture requirement**.
9. Review the actual page title, table count, data-row count, character count, compatibility result, and capture preview.

After changing extension files, return to `chrome://extensions` and select the extension's **Reload** action. Reload the source webpage before testing another capture.

## Permissions

- `activeTab`: temporarily identifies the webpage where the user activated the extension.
- `scripting`: runs the capture code in that active tab only after **Capture requirement** is selected.
- `storage`: holds the temporary capture in `chrome.storage.session`.

The extension has no host permissions, background service worker, automatic injection, or access to browser history, cookies, credentials, downloads, clipboard content, or unrelated page storage.

## Capture behavior

The extension prefers a visible `main` region. If no `main` exists, it selects a single `article` only when that article represents most of the page; otherwise it falls back to `body`.

Visible page text and tables are captured separately. Tables retain captions, headers, row order, cell order, ERP strings, quantity formatting, units, and Unicode technical symbols. Scripts, styles, hidden elements, forms, form values, navigation, footers, frames, cookies, and browser storage are not captured.

The deterministic preview contains:

- Page title and source URL.
- Visible text from the selected content region.
- Generic table captions, headers, and ordered cell values.

Captured webpage content is treated as untrusted text and previewed with `textContent`. It is never executed or interpreted as extension instructions.

## Temporary storage and limits

- Captures use `chrome.storage.session`, are scoped to their source tab and exact URL, and expire after 30 minutes.
- Navigating to a different URL in the same tab invalidates its previous capture.
- A same-URL capture displays its capture time and asks the user to recapture if dynamic content may have changed.
- A new capture replaces the previous capture for that tab.
- Captures above 256 KiB are rejected explicitly. Rows and text are never silently truncated.
- Captures over 12,000 serialized characters but under 256 KiB remain available for review and clearing, with a warning that they do not fit ProjectSmartFill's current input limit.

Session storage is cleared when the browser session ends. Expired records are removed when encountered.

## Sagasu destinations

The popup supports only:

- Development: `http://localhost:3000/projects/new`
- Production: `https://sagasu-73d5f5d9fdd0.herokuapp.com/projects/new`

The current Sagasu origin selects the matching environment automatically. Other pages use the current session preference or Development by default. **Open project form in Sagasu** only opens the existing form; it does not send the captured content in Phase 2.

## Manual acceptance

Live DOM capture must be verified manually; automated serialization tests are not proof that Chrome injected and executed the capture successfully.

### P201-E001

1. Open `/nexaris/request-p201-e001.html` and capture it.
2. Confirm the actual page title and URL.
3. Confirm requester Mr. Takeshi, Electrical Engineering, approved budget USD 2,000,000, and the engineering notes appear.
4. Confirm one captured table with eight data rows.
5. Confirm ERP codes `10002001`, `10002002`, and `11000006`, five `New` values, exact descriptions, quantities, units, and technical symbols.

### PR-2026-1047

1. Open `/nexaris/request-1047.html` in the same tab and reopen the popup.
2. Confirm the P201-E001 capture is not treated as current.
3. Capture and confirm Workshop equipment, two data rows, Bench vise and Digital caliper details.

### PR-2026-1048

1. Open `/nexaris/request-1048.html` in the same tab and reopen the popup.
2. Confirm the PR-2026-1047 capture is not treated as current.
3. Capture and confirm Production line maintenance materials, four data rows, metadata, notes, descriptions, quantities, and units.

Also test a normal webpage without a table; meaningful visible text should still capture successfully and report zero tables and zero table rows.

## Automated checks

From the repository root:

```bash
node --test extensions/sagasu-connect/tests/capture-utils.test.js
node --check extensions/sagasu-connect/capture-utils.js
node --check extensions/sagasu-connect/capture.js
node --check extensions/sagasu-connect/popup.js
node -e 'JSON.parse(require("node:fs").readFileSync("extensions/sagasu-connect/manifest.json", "utf8"))'
```

## Phase 2 limitations

Sagasu Connect does not currently capture cross-origin frames, Shadow DOM, canvas or image text, PDFs, attachments, virtualized rows not present in the DOM, unsaved form values, or content reached through background navigation. It does not perform screenshot processing, AI extraction, Smart Fill submission, project creation, or any remote transmission.

Phase 3 must not begin until the unpacked extension has been manually tested against all three Nexaris requirements.
