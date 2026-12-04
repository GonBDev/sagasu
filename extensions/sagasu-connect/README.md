# Sagasu Connect 1.0.1

Sagasu Connect is a Chrome Manifest V3 extension that captures visible purchasing requirements from a webpage and securely hands the captured text to Sagasu's existing Smart Fill form. The buyer remains in control: Smart Fill prepares an editable project draft, and Sagasu Connect never creates or saves the project automatically.

Sagasu Connect is currently validated against the fictional Nexaris Engineering Portal included with this repository. It does not claim universal compatibility with procurement platforms or arbitrary enterprise applications.

## Install or reload locally

1. Start Sagasu and open `http://localhost:3000/nexaris/index.html`.
2. In Chrome or a compatible Chromium browser, open `chrome://extensions`.
3. Enable **Developer mode**.
4. Select **Load unpacked** and choose `extensions/sagasu-connect`.
5. Pin **Sagasu Connect** to the browser toolbar.
6. After changing extension files, use the extension's **Reload** action on `chrome://extensions`, then reload the source webpage.

## Buyer workflow

1. Open a visible purchasing requirement in Nexaris.
2. Open Sagasu Connect. The compact view shows the current page, destination, and **Capture & open in Sagasu**.
3. Select the primary action. The extension takes a fresh capture, opens a new `/projects/new` tab, and transfers the captured text only to that tab.
4. If necessary, sign in as an authorized buyer in the opened tab. Delivery resumes only when that same tab reaches the exact new-project page.
5. Sagasu's existing Smart Fill request runs once. Review and edit every populated field and use the normal material preview before manually creating the project.

**Capture details & settings** is collapsed by default. It contains capture statistics, compatibility, timestamp, source URL, plain-text preview, capture/recapture and clear controls, the Development/Production selector, and a manual open-without-transfer fallback.

## Permissions

- `activeTab`: identifies the page on which the buyer invokes the extension.
- `scripting`: captures the active page and delivers plain text to the explicit Sagasu receiver.
- `storage`: keeps short-lived captures and transfer state in `chrome.storage.session`.
- `http://localhost:3000/*`: permits delivery to the local Sagasu application.
- `https://www.sagasu.work/*`: permits delivery to the canonical production Sagasu application.
- `https://sagasu.work/*`: permits production authentication and canonical-domain redirects.
- `https://sagasu-73d5f5d9fdd0.herokuapp.com/*`: permits delivery to the approved production Sagasu origin.

The extension does not request access to browser history, cookies, credentials, downloads, clipboard content, or unrelated origins. The background service worker coordinates the approved destination tab after the popup closes; it does not read authentication data.

## Capture behavior

The extension prefers a visible `main` region. If no `main` exists, it selects a single `article` only when that article represents most of the page; otherwise it falls back to `body`.

Visible page text and tables are captured separately. Tables retain captions, headers, row order, cell order, ERP strings, quantity formatting, units, and Unicode technical symbols. Scripts, styles, hidden elements, forms, form values, navigation, footers, frames, cookies, and browser storage are excluded.

Captured webpage content is untrusted plain text. The preview uses `textContent`, and the handoff supplies the text to the existing Smart Fill input rather than executing or interpreting it as extension instructions.

## Secure transfer architecture

Each primary action creates a unique, short-lived transfer record. Delivery requires all of the following:

- a fresh capture from the current source tab and exact URL;
- an approved destination origin and the exact `/projects/new` path, without query parameters or fragments;
- the destination tab opened for that transfer;
- an unexpired transfer in an eligible state;
- the explicit, ready Sagasu Connect receiver on the Smart Fill form;
- a payload within Smart Fill's 12,000-character limit.

Captured procurement data is never placed in a URL. The receiver reuses the normal Rails form, `FormData` request, CSRF token, Devise authentication, Pundit authorization, loading/error presentation, and fill-only-empty-fields behavior.

The receiver records the transfer identifier before starting Smart Fill. The service worker claims a transfer before injection, accepts only the matching acknowledgement, and immediately removes the transfer payload after Sagasu accepts it. Repeated tab events, acknowledgements, Stimulus connections, Turbo navigation, and page refreshes cannot start the same automatic transfer again.

Transfer acceptance means only that Sagasu accepted the source text. Sagasu's own interface reports whether Smart Fill is processing, succeeds, or fails.

## Authentication, expiration, and recovery

- Captures expire after 30 minutes, remain bound to their source tab and exact URL, and are replaced by a new capture for that tab.
- A primary handoff requires a capture made in the preceding 30 seconds.
- Pending transfers expire after 10 minutes.
- Session data ends with the browser session; expired records are removed when encountered.
- Successful acknowledgement deletes the transfer payload immediately while leaving the original capture temporarily available.
- A sign-in redirect is accepted only on an approved Sagasu origin in the intended destination tab.
- Unexpected redirects, missing authorization, closed/unavailable destination tabs, non-empty destination forms, and unavailable receivers stop automatic delivery without overwriting buyer data.
- If delivery becomes uncertain after a service-worker interruption, the extension does not automatically retry a potentially billable AI request. Check the Sagasu tab, then explicitly capture again if needed.
- If Smart Fill fails after accepted delivery, the source textarea remains populated so the buyer can use the existing manual **Fill with AI** action.
- **Open Sagasu without transfer** provides a manual recovery route; the capture preview remains available while its retention period is valid.

Nothing is silently truncated. Captures above 256 KiB are rejected. Captures above 12,000 characters but within the storage limit may be reviewed and cleared but cannot be transferred to Smart Fill.

## Fixed destinations

- Development: `http://localhost:3000/projects/new`
- Production: `https://www.sagasu.work/projects/new`

The localhost, canonical `sagasu.work`, apex-domain, and legacy Heroku origins select the matching environment automatically. Production transfers open the canonical `https://www.sagasu.work/projects/new` destination. Otherwise, the saved session preference or Development is used. The destination selector cannot configure arbitrary origins.

## Manual acceptance

Live DOM capture, browser extension injection, authentication continuation, and visual behavior require manual verification; the automated unit tests do not replace these checks.

### Main P201-E001 scenario

1. Reload the unpacked extension and authenticate in Sagasu as an authorized buyer.
2. Open `/nexaris/request-p201-e001.html` and select **Capture & open in Sagasu**.
3. Confirm a new `/projects/new` tab opens and Smart Fill runs exactly once with the existing loading experience.
4. Confirm requisition `P201-E001`, requester Mr. Takeshi, Electrical Engineering, and budget USD 2,000,000 are populated.
5. Confirm all eight materials remain in their original order.
6. Confirm ERP codes `10002001`, `10002002`, and `11000006`; the other five materials remain uncoded.
7. Confirm descriptions, quantities, units, five cable lines totaling 29,000 M, and three distribution-equipment lines totaling 44 EA.
8. Confirm no project is persisted automatically and the buyer can review, modify, preview materials, and create it normally.

These expected values validate the fictional scenario; they are not hardcoded extraction values.

### Additional scenarios

- Capture `/nexaris/request-1047.html` and `/nexaris/request-1048.html`; confirm their independent metadata, row order, quantities, and units respect existing Sagasu validations.
- Navigate to another requirement in the same source tab; confirm the previous capture is not reused and the primary action captures the current page freshly.
- Start logged out; confirm only the intended destination tab may continue after sign-in and the sign-in page never receives the payload.
- Use an account without project-creation permission; confirm no transfer or project creation occurs and recovery guidance remains available.
- Stop the local server or use an unavailable destination; confirm a clear failure without losing the temporary capture.
- Capture content over the Smart Fill limit; confirm the warning remains outside the collapsed details, no transfer starts, and the full capture can still be reviewed when within 256 KiB.
- Refresh the destination after successful acceptance; confirm Smart Fill does not run again.
- Simulate a Smart Fill failure; confirm the source remains populated and manual **Fill with AI** retry is available.
- Verify all advanced controls: capture-only, recapture, clear, preview, Development/Production selection, and open-without-transfer.
- Confirm narrow popup content remains usable at approximately 340 pixels wide and critical errors are visible while details are collapsed.

## Automated checks

From the repository root:

```bash
node --test extensions/sagasu-connect/tests/capture-utils.test.js extensions/sagasu-connect/tests/transfer-utils.test.js
node --check extensions/sagasu-connect/capture-utils.js
node --check extensions/sagasu-connect/capture.js
node --check extensions/sagasu-connect/transfer-utils.js
node --check extensions/sagasu-connect/service-worker.js
node --check extensions/sagasu-connect/popup.js
node -e 'JSON.parse(require("node:fs").readFileSync("extensions/sagasu-connect/manifest.json", "utf8"))'
bin/rails test test/controllers/projects_controller_test.rb
```

## Current capture limitations

Sagasu Connect does not capture cross-origin frames, Shadow DOM, canvas or image text, PDFs, attachments, virtualized rows absent from the DOM, unsaved form values, or content reached through background navigation. It does not bypass Sagasu authentication or authorization, inspect credentials, provide backend progress reporting, create projects automatically, or replace the buyer's review and material-confirmation workflow.
