# Nexaris Engineering Portal

Nexaris is a fictional proprietary Engineering System used for the Sagasu Demo Day story. It is static content hosted by the existing Sagasu Rails application and contains no real company, employee, procurement, or authentication data.

## URLs

With Sagasu running locally:

- Portal dashboard: <http://localhost:3000/nexaris/index.html>
- Kagoshima requirement: <http://localhost:3000/nexaris/request-p201-e001.html>
- Secondary requirement PR-2026-1047: <http://localhost:3000/nexaris/request-1047.html>
- Secondary requirement PR-2026-1048: <http://localhost:3000/nexaris/request-1048.html>

The production pages use the same paths under the Sagasu host.

## Main demonstration requirement

Engineering requisition `P201-E001` represents the published requirement for **Kagoshima Harbor Expansion Electrical Infrastructure**. It contains exactly eight material lines:

- Three materials with existing ERP codes.
- Five new materials without assigned ERP codes.
- Five cable materials totaling 29,000 M.
- Three distribution-panel materials totaling 44 EA.

The page exposes its metadata and materials as ordinary visible HTML. The material list uses a semantic table so future browser integration can capture the actual content and row relationships.

## Sagasu Connect

Phase 1 establishes Nexaris as the source system for the demonstration requirement. A future Sagasu Connect browser extension will capture visible requirement data from Nexaris and transfer it to Sagasu.

There are no hidden import payloads, Sagasu project fixtures, API credentials, or extension code in this directory. The secondary requirements intentionally retain independent material datasets so future capture behavior can be tested against more than one page.
