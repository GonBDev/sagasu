# Notes to Developers

## Project deletion — current behavior and limitations

Project deletion is intentionally limited because projects can contain procurement and audit history.

### Current behavior

- Only projects with `draft` or `returned` status are eligible for deletion.
- The owning user needs the `BUYER` role. An `ADMIN` may delete an eligible project belonging to another user.
- A project with any approvals or reviews cannot be deleted, even when its status would otherwise allow deletion.
- Deleting an eligible project also deletes its project-owned working data:
  - items;
  - item groups;
  - group-supplier selections and AI suggestions;
  - AI runs; and
  - bidder-list versions.
- Shared master records are preserved, including users and suppliers.
- The operation runs in a database transaction. If a dependent record cannot be removed, the deletion rolls back instead of leaving partially deleted project data.

### Limitations and points to review later

- There is no archive or soft-delete flow. Deletion permanently removes the project and its working data.
- Bidder-list versions are deleted with an eligible project. If saved versions later become part of the formal audit trail before an approval exists, they may need the same deletion protection as approvals and reviews.
- Reviews currently block deletion regardless of review status or visibility. Revisit only if the business distinguishes formal audit comments from disposable draft comments.
- The cleanup order is enforced through Rails association callbacks because the foreign keys do not use database cascades. New project-owned associations must be added deliberately and tested so they cannot cause `ActiveRecord::InvalidForeignKey` or leave orphaned data.
- The controller handles known deletion failures with a redirect and alert. It does not currently show which specific dependent record caused a raw foreign-key failure.
- The current policy does not permit deletion of `pending_approval` or `approved` projects, including for `ADMIN`. Changing that boundary requires an explicit procurement and audit decision, not only a UI change.
