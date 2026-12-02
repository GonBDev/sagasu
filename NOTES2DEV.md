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

## Future project — Refactor the project workspace view

### Objective

Reduce the size and risk of `app/views/projects/show.html.erb` without changing workflow, authorization, bidder-list versioning, or approval behavior.

### Current issues

- The view prepares groups, material collections, workflow completion, and routes.
- It performs database access for item groups and selected suppliers.
- Materials, groups, suppliers, and approval workspaces are selected inside one large template.
- Sidebar markup and workflow-navigation decisions are difficult to test independently.

### Proposed implementation

1. Move all queries and workflow-state calculation into `ProjectsController#show` or a read-only presenter.
2. Introduce a single workflow-progress object used by Project Show and, later, Dashboard/Projects Index.
3. Extract:
   - `projects/_identity_header.html.erb`;
   - `projects/_workflow_navigation.html.erb`;
   - `projects/_group_summary.html.erb`;
   - `projects/_draft_bidder_list.html.erb`; and
   - `projects/_material_entry.html.erb`.
4. Keep the current step routes and Turbo Frame identifier unchanged.
5. Preserve every Pundit check and pass computed permissions into partials explicitly.
6. Add request tests for all four steps and buyer, approver, viewer, auditor, and admin boundaries.

### Acceptance criteria

- No Active Record query originates from a project ERB template.
- The current routes, Turbo navigation, form values, validation errors, and authorization behavior are unchanged.
- Bidder-list snapshot comparison remains exact.
- The full test suite passes.

## Future project — Split page stylesheets by feature

### Objective

Replace the growing `app/assets/stylesheets/pages/_index.scss` with feature-owned Sass partials while retaining Sprockets and SassC.

### Proposed structure

- `pages/_projects.scss`
- `pages/_dashboard.scss`
- `pages/_messages.scss`
- `pages/_settings.scss`
- `pages/_enablement.scss`
- `pages/_suppliers.scss`
- `pages/_approvals.scss`

### Implementation notes

1. Continue to use `@import`; do not introduce `@use`, Propshaft, or Dart Sass.
2. Move one complete feature at a time and preserve selector order where cascade behavior matters.
3. Remove the superseded Supplier Detail rules rather than moving both old and new blocks.
4. Keep shared primitives in `components/`, including status badges, empty states, section headings, and back links.
5. Compile assets and compare generated selector behavior after each feature move.

### Acceptance criteria

- `pages/_index.scss` only imports feature partials.
- No duplicate Supplier Detail rules remain.
- Assets precompile successfully.
- No visual selector or responsive breakpoint is lost.

## Future project — Dashboard component and workflow consolidation

### Objective

Simplify Dashboard templates and make workflow interpretation consistent across Dashboard, Projects Index, and Project Show.

### Proposed implementation

1. Extract metric-card and task-row partials.
2. Move workflow completion into the shared read-only presenter introduced by the Project Workspace refactor.
3. Decide with product whether Dashboard should show 6 projects while Projects Index remains paginated.
4. Retain role-scoped tasks and policy-aware project actions.
5. Add focused tests for multi-role users and each project status.

### Acceptance criteria

- Workflow completion has one source of truth.
- Dashboard queries remain batched.
- Task visibility and additive RBAC behavior remain unchanged.

## Future decision — Project workspace focus and mobile actions

Evaluate these changes together after the structural workspace refactor:

- replace workflow-link autofocus with focus on the newly rendered workspace heading after Turbo navigation;
- announce completed/current workflow steps more explicitly to assistive technology;
- audit all destructive confirmations for consistent language; and
- prototype a mobile sticky primary-action bar.

Do not implement a sticky action until the primary action for every workflow state and read-only role is defined.

## Future project — Supplier directory and profile follow-up

### Scope

1. Remove the superseded Supplier Detail CSS during the stylesheet split.
2. Add `aria-current` and disabled-link behavior to pagination, and verify keyboard navigation.
3. Extract a shared supplier-identity presentation used by grid and table modes without making the whole card a nested link.
4. Consider an accessible copy-email control with a visible and announced success message.
5. Keep compliance, qualification, and performance features absent until real models, policies, and data exist.

### Acceptance criteria

- Supplier search, filters, display mode, and page parameters remain stable.
- Supplier and review policies remain unchanged.
- No simulated compliance or qualification state is introduced.

## Future project — Settings and Enablement usability

### Scope

1. Add page-specific `content_for :title` values to Settings and all Enablement views.
2. Add descriptive, visually hidden captions to reference-value tables.
3. Design a compact mobile action menu or stacked mobile representation for value actions.
4. Disable or omit Move Up/Down at list boundaries.
5. Preserve query and status filters after create, edit, promote, demote, reorder, and activation actions.
6. Decide whether deactivation needs confirmation, undo, or only success feedback.

### Constraints

- Keep server-side authorization on every mutation.
- Preserve preferred ordering and active/inactive semantics.
- Do not change reference-list data models as part of the UI project.

## Future project — Authentication and account view family

### Scope

1. Audit all Devise screens as one design family.
2. Add page-specific titles and consistent Sagasu identity/copy.
3. Standardize password guidance, field help, and validation summaries.
4. Keep avatar validation adjacent to the upload control.
5. Separate account cancellation visually from ordinary profile updates.
6. Verify keyboard order, error announcement, and mobile layout across sign-in, sign-up, password reset, confirmation, unlock, and account editing.

### Constraints

- Preserve Devise routes, parameter sanitization, and authentication behavior.
- Do not weaken password, confirmation, or avatar validation.
