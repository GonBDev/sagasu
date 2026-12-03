# This file is auto-generated from the current state of the database. Instead
# of editing this file, please use the migrations feature of Active Record to
# incrementally modify your database, and then regenerate this schema definition.
#
# This file is the source Rails uses to define your schema when running `bin/rails
# db:schema:load`. When creating a new database, `bin/rails db:schema:load` tends to
# be faster and is potentially less error prone than running all of your
# migrations from scratch. Old migrations may fail to apply correctly if those
# migrations use external dependencies or application code.
#
# It's strongly recommended that you check this file into your version control system.

ActiveRecord::Schema[8.1].define(version: 2026_12_03_080352) do
  # These are extensions that must be enabled in order to support this database
  enable_extension "pg_catalog.plpgsql"

  create_table "active_storage_attachments", force: :cascade do |t|
    t.string "name", null: false
    t.string "record_type", null: false
    t.bigint "record_id", null: false
    t.bigint "blob_id", null: false
    t.datetime "created_at", null: false
    t.index ["blob_id"], name: "index_active_storage_attachments_on_blob_id"
    t.index ["record_type", "record_id", "name", "blob_id"], name: "index_active_storage_attachments_uniqueness", unique: true
  end

  create_table "active_storage_blobs", force: :cascade do |t|
    t.string "key", null: false
    t.string "filename", null: false
    t.string "content_type"
    t.text "metadata"
    t.string "service_name", null: false
    t.bigint "byte_size", null: false
    t.string "checksum"
    t.datetime "created_at", null: false
    t.index ["key"], name: "index_active_storage_blobs_on_key", unique: true
  end

  create_table "active_storage_variant_records", force: :cascade do |t|
    t.bigint "blob_id", null: false
    t.string "variation_digest", null: false
    t.index ["blob_id", "variation_digest"], name: "index_active_storage_variant_records_uniqueness", unique: true
  end

  create_table "ai_runs", force: :cascade do |t|
    t.bigint "project_id", null: false
    t.bigint "user_id", null: false
    t.text "kind", null: false
    t.text "model"
    t.text "prompt"
    t.text "output"
    t.text "status"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["project_id"], name: "index_ai_runs_on_project_id"
    t.index ["user_id"], name: "index_ai_runs_on_user_id"
  end

  create_table "approvals", force: :cascade do |t|
    t.bigint "project_id", null: false
    t.bigint "approver_id", null: false
    t.text "status", default: "pending", null: false
    t.text "comment"
    t.datetime "decided_at"
    t.jsonb "snapshot"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.bigint "bidder_list_version_id"
    t.index ["approver_id"], name: "index_approvals_on_approver_id"
    t.index ["bidder_list_version_id"], name: "index_approvals_on_bidder_list_version_id"
    t.index ["project_id"], name: "index_approvals_on_one_pending_version_per_project", unique: true, where: "((status = 'pending'::text) AND (bidder_list_version_id IS NOT NULL))"
    t.index ["project_id"], name: "index_approvals_on_project_id"
  end

  create_table "bidder_list_versions", force: :cascade do |t|
    t.bigint "project_id", null: false
    t.bigint "created_by_id", null: false
    t.integer "version_number", null: false
    t.jsonb "snapshot", null: false
    t.text "change_reason"
    t.datetime "created_at", null: false
    t.index ["created_by_id"], name: "index_bidder_list_versions_on_created_by_id"
    t.index ["project_id", "version_number"], name: "index_bidder_list_versions_on_project_id_and_version_number", unique: true
    t.check_constraint "version_number > 0", name: "bidder_list_versions_positive_number"
  end

  create_table "chats", force: :cascade do |t|
    t.bigint "participant_one_id", null: false
    t.bigint "participant_two_id", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["participant_one_id", "participant_two_id"], name: "index_chats_on_participant_one_id_and_participant_two_id", unique: true
    t.index ["participant_two_id"], name: "index_chats_on_participant_two_id"
    t.check_constraint "participant_one_id <= participant_two_id", name: "chats_ordered_participants"
  end

  create_table "group_suppliers", force: :cascade do |t|
    t.bigint "item_group_id", null: false
    t.bigint "supplier_id", null: false
    t.bigint "ai_run_id"
    t.boolean "ai_suggested", default: false, null: false
    t.text "ai_reason"
    t.boolean "selected", default: false, null: false
    t.text "feedback_reason"
    t.text "source", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["ai_run_id"], name: "index_group_suppliers_on_ai_run_id"
    t.index ["item_group_id", "supplier_id"], name: "index_group_suppliers_on_item_group_id_and_supplier_id", unique: true
    t.index ["supplier_id"], name: "index_group_suppliers_on_supplier_id"
  end

  create_table "homologations", force: :cascade do |t|
    t.string "supplier_erp_vendor_id", null: false
    t.string "certificate_number"
    t.date "certificate_date", null: false
    t.date "expiration_date", null: false
    t.string "certification_office", default: "BV", null: false
    t.string "homologation_type", null: false
    t.text "notes"
    t.string "source_system", null: false
    t.datetime "last_synced_at"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["expiration_date"], name: "index_homologations_on_expiration_date"
    t.index ["source_system", "supplier_erp_vendor_id", "certification_office", "certificate_number"], name: "idx_homologations_external_certificate", unique: true, where: "((certificate_number IS NOT NULL) AND ((certificate_number)::text <> ''::text))"
    t.index ["supplier_erp_vendor_id", "certificate_date"], name: "idx_homologations_supplier_date", order: { certificate_date: :desc }
    t.index ["supplier_erp_vendor_id"], name: "index_homologations_on_supplier_erp_vendor_id"
    t.check_constraint "expiration_date >= certificate_date", name: "homologations_valid_date_range"
  end

  create_table "item_groups", force: :cascade do |t|
    t.bigint "project_id", null: false
    t.text "title", null: false
    t.text "description"
    t.text "ai_reason"
    t.integer "position"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["project_id"], name: "index_item_groups_on_project_id"
  end

  create_table "items", force: :cascade do |t|
    t.bigint "project_id", null: false
    t.bigint "item_group_id"
    t.text "erp_material"
    t.text "description"
    t.decimal "quantity"
    t.text "unit_of_measure"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["item_group_id"], name: "index_items_on_item_group_id"
    t.index ["project_id"], name: "index_items_on_project_id"
  end

  create_table "messages", force: :cascade do |t|
    t.bigint "chat_id", null: false
    t.bigint "sender_id", null: false
    t.text "content", null: false
    t.datetime "read_at"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.bigint "task_id"
    t.index ["chat_id"], name: "index_messages_on_chat_id"
    t.index ["sender_id"], name: "index_messages_on_sender_id"
    t.index ["task_id"], name: "index_messages_on_task_id", unique: true
  end

  create_table "projects", force: :cascade do |t|
    t.bigint "user_id", null: false
    t.text "title", null: false
    t.text "erp_rfq"
    t.text "scope"
    t.text "client_name"
    t.text "client_area"
    t.decimal "budget_amount"
    t.text "budget_currency"
    t.text "status", default: "draft", null: false
    t.text "buyer_comment"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["user_id"], name: "index_projects_on_user_id"
  end

  create_table "purchase_histories", force: :cascade do |t|
    t.string "po_order", null: false
    t.string "po_position", null: false
    t.string "supplier_erp_vendor_id", null: false
    t.string "buyer"
    t.date "purchase_date"
    t.string "erp_material"
    t.text "description", null: false
    t.string "unit_of_measure"
    t.decimal "quantity", precision: 18, scale: 6
    t.string "currency"
    t.decimal "unit_price", precision: 20, scale: 6
    t.decimal "price_unit", precision: 18, scale: 6, default: "1.0", null: false
    t.decimal "subtotal", precision: 20, scale: 4
    t.string "status", null: false
    t.string "source_system", default: "SAP", null: false
    t.datetime "last_synced_at"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["erp_material"], name: "index_purchase_histories_on_erp_material"
    t.index ["source_system", "po_order", "po_position"], name: "idx_purchase_histories_external_position", unique: true
    t.index ["supplier_erp_vendor_id", "purchase_date"], name: "idx_purchase_histories_supplier_date", order: { purchase_date: :desc }
    t.index ["supplier_erp_vendor_id"], name: "index_purchase_histories_on_supplier_erp_vendor_id"
    t.check_constraint "price_unit > 0::numeric", name: "purchase_histories_positive_price_unit"
  end

  create_table "reference_lists", force: :cascade do |t|
    t.string "code", null: false
    t.string "name", null: false
    t.text "description"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["code"], name: "index_reference_lists_on_code", unique: true
  end

  create_table "reference_values", force: :cascade do |t|
    t.bigint "reference_list_id", null: false
    t.string "code", null: false
    t.string "label", null: false
    t.boolean "active", default: true, null: false
    t.integer "position", default: 0, null: false
    t.jsonb "metadata", default: {}, null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["reference_list_id", "code"], name: "index_reference_values_on_reference_list_id_and_code", unique: true
    t.index ["reference_list_id"], name: "index_reference_values_on_reference_list_id"
    t.check_constraint "\"position\" >= 0", name: "reference_values_position_non_negative"
  end

  create_table "reviews", force: :cascade do |t|
    t.bigint "user_id", null: false
    t.bigint "supplier_id", null: false
    t.bigint "project_id"
    t.integer "rating"
    t.text "comment"
    t.text "visibility", default: "organization", null: false
    t.boolean "ai_usable", default: true, null: false
    t.text "status", default: "unverified", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.bigint "bidder_list_version_id"
    t.index ["bidder_list_version_id"], name: "index_reviews_on_bidder_list_version_id"
    t.index ["project_id"], name: "index_reviews_on_project_id"
    t.index ["supplier_id"], name: "index_reviews_on_supplier_id"
    t.index ["user_id"], name: "index_reviews_on_user_id"
    t.check_constraint "rating IS NULL OR rating >= 1 AND rating <= 5", name: "reviews_rating_range"
  end

  create_table "solid_cable_messages", force: :cascade do |t|
    t.binary "channel", null: false
    t.binary "payload", null: false
    t.datetime "created_at", null: false
    t.bigint "channel_hash", null: false
    t.index ["channel_hash"], name: "index_solid_cable_messages_on_channel_hash"
    t.index ["created_at"], name: "index_solid_cable_messages_on_created_at"
  end

  create_table "solid_cache_entries", force: :cascade do |t|
    t.binary "key", null: false
    t.binary "value", null: false
    t.datetime "created_at", null: false
    t.bigint "key_hash", null: false
    t.integer "byte_size", null: false
    t.index ["byte_size"], name: "index_solid_cache_entries_on_byte_size"
    t.index ["key_hash", "byte_size"], name: "index_solid_cache_entries_on_key_hash_and_byte_size"
    t.index ["key_hash"], name: "index_solid_cache_entries_on_key_hash", unique: true
  end

  create_table "solid_queue_batch_executions", force: :cascade do |t|
    t.bigint "job_id", null: false
    t.bigint "batch_id", null: false
    t.datetime "created_at", null: false
    t.index ["batch_id"], name: "index_solid_queue_batch_executions_on_batch_id"
    t.index ["job_id"], name: "index_solid_queue_batch_executions_on_job_id", unique: true
  end

  create_table "solid_queue_batches", force: :cascade do |t|
    t.string "active_job_batch_id"
    t.string "description"
    t.text "on_finish"
    t.text "on_success"
    t.text "on_failure"
    t.text "metadata"
    t.integer "total_jobs", default: 0, null: false
    t.integer "completed_jobs", default: 0, null: false
    t.integer "failed_jobs", default: 0, null: false
    t.datetime "enqueued_at"
    t.datetime "finished_at"
    t.datetime "failed_at"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["active_job_batch_id"], name: "index_solid_queue_batches_on_active_job_batch_id", unique: true
    t.index ["finished_at"], name: "index_solid_queue_batches_on_finished_at"
  end

  create_table "solid_queue_blocked_executions", force: :cascade do |t|
    t.bigint "job_id", null: false
    t.string "queue_name", null: false
    t.integer "priority", default: 0, null: false
    t.string "concurrency_key", null: false
    t.datetime "expires_at", null: false
    t.datetime "created_at", null: false
    t.index ["concurrency_key", "priority", "job_id"], name: "index_solid_queue_blocked_executions_for_release"
    t.index ["expires_at", "concurrency_key"], name: "index_solid_queue_blocked_executions_for_maintenance"
    t.index ["job_id"], name: "index_solid_queue_blocked_executions_on_job_id", unique: true
  end

  create_table "solid_queue_claimed_executions", force: :cascade do |t|
    t.bigint "job_id", null: false
    t.bigint "process_id"
    t.datetime "created_at", null: false
    t.index ["job_id"], name: "index_solid_queue_claimed_executions_on_job_id", unique: true
    t.index ["process_id", "job_id"], name: "index_solid_queue_claimed_executions_on_process_id_and_job_id"
  end

  create_table "solid_queue_failed_executions", force: :cascade do |t|
    t.bigint "job_id", null: false
    t.text "error"
    t.datetime "created_at", null: false
    t.index ["job_id"], name: "index_solid_queue_failed_executions_on_job_id", unique: true
  end

  create_table "solid_queue_jobs", force: :cascade do |t|
    t.string "queue_name", null: false
    t.string "class_name", null: false
    t.text "arguments"
    t.integer "priority", default: 0, null: false
    t.string "active_job_id"
    t.datetime "scheduled_at"
    t.datetime "finished_at"
    t.string "concurrency_key"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.bigint "batch_id"
    t.index ["active_job_id"], name: "index_solid_queue_jobs_on_active_job_id"
    t.index ["batch_id"], name: "index_solid_queue_jobs_on_batch_id"
    t.index ["class_name"], name: "index_solid_queue_jobs_on_class_name"
    t.index ["finished_at"], name: "index_solid_queue_jobs_on_finished_at"
    t.index ["queue_name", "finished_at"], name: "index_solid_queue_jobs_for_filtering"
    t.index ["scheduled_at", "finished_at"], name: "index_solid_queue_jobs_for_alerting"
  end

  create_table "solid_queue_pauses", force: :cascade do |t|
    t.string "queue_name", null: false
    t.datetime "created_at", null: false
    t.index ["queue_name"], name: "index_solid_queue_pauses_on_queue_name", unique: true
  end

  create_table "solid_queue_processes", force: :cascade do |t|
    t.string "kind", null: false
    t.datetime "last_heartbeat_at", null: false
    t.bigint "supervisor_id"
    t.integer "pid", null: false
    t.string "hostname"
    t.text "metadata"
    t.datetime "created_at", null: false
    t.string "name", null: false
    t.index ["last_heartbeat_at"], name: "index_solid_queue_processes_on_last_heartbeat_at"
    t.index ["name", "supervisor_id"], name: "index_solid_queue_processes_on_name_and_supervisor_id", unique: true
    t.index ["supervisor_id"], name: "index_solid_queue_processes_on_supervisor_id"
  end

  create_table "solid_queue_ready_executions", force: :cascade do |t|
    t.bigint "job_id", null: false
    t.string "queue_name", null: false
    t.integer "priority", default: 0, null: false
    t.datetime "created_at", null: false
    t.index ["job_id"], name: "index_solid_queue_ready_executions_on_job_id", unique: true
    t.index ["priority", "job_id"], name: "index_solid_queue_poll_all"
    t.index ["queue_name", "priority", "job_id"], name: "index_solid_queue_poll_by_queue"
  end

  create_table "solid_queue_recurring_executions", force: :cascade do |t|
    t.bigint "job_id", null: false
    t.string "task_key", null: false
    t.datetime "run_at", null: false
    t.datetime "created_at", null: false
    t.index ["job_id"], name: "index_solid_queue_recurring_executions_on_job_id", unique: true
    t.index ["task_key", "run_at"], name: "index_solid_queue_recurring_executions_on_task_key_and_run_at", unique: true
  end

  create_table "solid_queue_recurring_tasks", force: :cascade do |t|
    t.string "key", null: false
    t.string "schedule", null: false
    t.string "command", limit: 2048
    t.string "class_name"
    t.text "arguments"
    t.string "queue_name"
    t.integer "priority", default: 0
    t.boolean "static", default: true, null: false
    t.text "description"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["key"], name: "index_solid_queue_recurring_tasks_on_key", unique: true
    t.index ["static"], name: "index_solid_queue_recurring_tasks_on_static"
  end

  create_table "solid_queue_scheduled_executions", force: :cascade do |t|
    t.bigint "job_id", null: false
    t.string "queue_name", null: false
    t.integer "priority", default: 0, null: false
    t.datetime "scheduled_at", null: false
    t.datetime "created_at", null: false
    t.index ["job_id"], name: "index_solid_queue_scheduled_executions_on_job_id", unique: true
    t.index ["scheduled_at", "priority", "job_id"], name: "index_solid_queue_dispatch_all"
  end

  create_table "solid_queue_semaphores", force: :cascade do |t|
    t.string "key", null: false
    t.integer "value", default: 1, null: false
    t.datetime "expires_at", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["expires_at"], name: "index_solid_queue_semaphores_on_expires_at"
    t.index ["key", "value"], name: "index_solid_queue_semaphores_on_key_and_value"
    t.index ["key"], name: "index_solid_queue_semaphores_on_key", unique: true
  end

  create_table "suppliers", force: :cascade do |t|
    t.string "name", null: false
    t.string "primary_email"
    t.string "erp_vendor_id"
    t.string "sm_vendor_id"
    t.string "source_system"
    t.string "country_code"
    t.string "state_name"
    t.string "city"
    t.string "tax_id"
    t.string "tax_id_type_code"
    t.boolean "active"
    t.string "category"
    t.text "business_activity"
    t.text "description"
    t.string "website"
    t.text "ai_comments"
    t.string "tags", default: [], null: false, array: true
    t.string "size"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["erp_vendor_id"], name: "index_suppliers_on_erp_vendor_id", unique: true
  end

  create_table "tasks", force: :cascade do |t|
    t.bigint "assignee_id", null: false
    t.string "actionable_type", null: false
    t.bigint "actionable_id", null: false
    t.string "kind", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["actionable_type", "actionable_id", "kind"], name: "index_tasks_on_actionable_type_and_actionable_id_and_kind", unique: true
    t.index ["assignee_id"], name: "index_tasks_on_assignee_id"
  end

  create_table "user_roles", force: :cascade do |t|
    t.bigint "user_id", null: false
    t.string "role", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["user_id", "role"], name: "index_user_roles_on_user_id_and_role", unique: true
  end

  create_table "users", force: :cascade do |t|
    t.string "email", default: "", null: false
    t.string "encrypted_password", default: "", null: false
    t.string "reset_password_token"
    t.datetime "reset_password_sent_at"
    t.datetime "remember_created_at"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.text "name"
    t.string "title"
    t.bigint "reports_to_id"
    t.index ["email"], name: "index_users_on_email", unique: true
    t.index ["reports_to_id"], name: "index_users_on_reports_to_id"
    t.index ["reset_password_token"], name: "index_users_on_reset_password_token", unique: true
  end

  add_foreign_key "active_storage_attachments", "active_storage_blobs", column: "blob_id"
  add_foreign_key "active_storage_variant_records", "active_storage_blobs", column: "blob_id"
  add_foreign_key "ai_runs", "projects"
  add_foreign_key "ai_runs", "users"
  add_foreign_key "approvals", "bidder_list_versions"
  add_foreign_key "approvals", "projects"
  add_foreign_key "approvals", "users", column: "approver_id"
  add_foreign_key "bidder_list_versions", "projects"
  add_foreign_key "bidder_list_versions", "users", column: "created_by_id"
  add_foreign_key "chats", "users", column: "participant_one_id"
  add_foreign_key "chats", "users", column: "participant_two_id"
  add_foreign_key "group_suppliers", "ai_runs"
  add_foreign_key "group_suppliers", "item_groups"
  add_foreign_key "group_suppliers", "suppliers"
  add_foreign_key "item_groups", "projects"
  add_foreign_key "items", "item_groups"
  add_foreign_key "items", "projects"
  add_foreign_key "messages", "chats"
  add_foreign_key "messages", "tasks"
  add_foreign_key "messages", "users", column: "sender_id"
  add_foreign_key "projects", "users"
  add_foreign_key "reference_values", "reference_lists"
  add_foreign_key "reviews", "bidder_list_versions"
  add_foreign_key "reviews", "projects"
  add_foreign_key "reviews", "suppliers"
  add_foreign_key "reviews", "users"
  add_foreign_key "solid_queue_batch_executions", "solid_queue_batches", column: "batch_id", on_delete: :cascade
  add_foreign_key "solid_queue_batch_executions", "solid_queue_jobs", column: "job_id", on_delete: :cascade
  add_foreign_key "solid_queue_blocked_executions", "solid_queue_jobs", column: "job_id", on_delete: :cascade
  add_foreign_key "solid_queue_claimed_executions", "solid_queue_jobs", column: "job_id", on_delete: :cascade
  add_foreign_key "solid_queue_failed_executions", "solid_queue_jobs", column: "job_id", on_delete: :cascade
  add_foreign_key "solid_queue_ready_executions", "solid_queue_jobs", column: "job_id", on_delete: :cascade
  add_foreign_key "solid_queue_recurring_executions", "solid_queue_jobs", column: "job_id", on_delete: :cascade
  add_foreign_key "solid_queue_scheduled_executions", "solid_queue_jobs", column: "job_id", on_delete: :cascade
  add_foreign_key "tasks", "users", column: "assignee_id"
  add_foreign_key "user_roles", "users"
  add_foreign_key "users", "users", column: "reports_to_id", on_delete: :nullify
end
