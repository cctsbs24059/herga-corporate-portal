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

ActiveRecord::Schema[8.1].define(version: 2026_12_31_200000) do
  # These are extensions that must be enabled in order to support this database
  enable_extension "pg_catalog.plpgsql"

  create_table "change_approval_decisions", force: :cascade do |t|
    t.bigint "change_request_id", null: false
    t.bigint "change_risk_assessment_id", null: false
    t.bigint "decided_by_id", null: false
    t.string "decision", null: false
    t.text "rationale", null: false
    t.datetime "decided_at", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["change_request_id", "decided_by_id"], name: "idx_change_independent_decision", unique: true
    t.index ["change_request_id"], name: "index_change_approval_decisions_on_change_request_id"
    t.index ["change_risk_assessment_id"], name: "index_change_approval_decisions_on_change_risk_assessment_id"
    t.index ["decided_by_id"], name: "index_change_approval_decisions_on_decided_by_id"
    t.check_constraint "decision::text = ANY (ARRAY['Approve'::character varying, 'Reject'::character varying]::text[])", name: "chk_change_approval_decision"
  end

  create_table "change_cab_memberships", force: :cascade do |t|
    t.bigint "user_id", null: false
    t.bigint "configured_by_id", null: false
    t.string "membership_role", default: "Member", null: false
    t.boolean "active", default: false, null: false
    t.text "rationale", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["configured_by_id"], name: "index_change_cab_memberships_on_configured_by_id"
    t.index ["user_id"], name: "index_change_cab_memberships_on_user_id", unique: true
    t.check_constraint "membership_role::text = ANY (ARRAY['Member'::character varying, 'Chair'::character varying]::text[])", name: "chk_change_cab_role"
  end

  create_table "change_configuration_items", force: :cascade do |t|
    t.bigint "change_request_id", null: false
    t.bigint "cmdb_configuration_item_id", null: false
    t.text "description", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["change_request_id", "cmdb_configuration_item_id"], name: "idx_change_unique_ci", unique: true
    t.index ["change_request_id"], name: "index_change_configuration_items_on_change_request_id"
    t.index ["cmdb_configuration_item_id"], name: "index_change_configuration_items_on_cmdb_configuration_item_id"
  end

  create_table "change_events", force: :cascade do |t|
    t.bigint "change_request_id", null: false
    t.bigint "actor_id", null: false
    t.string "action", null: false
    t.text "rationale", null: false
    t.jsonb "previous_values", default: {}, null: false
    t.jsonb "new_values", default: {}, null: false
    t.datetime "occurred_at", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["actor_id"], name: "index_change_events_on_actor_id"
    t.index ["change_request_id", "occurred_at"], name: "index_change_events_on_change_request_id_and_occurred_at"
    t.index ["change_request_id"], name: "index_change_events_on_change_request_id"
  end

  create_table "change_implementation_records", force: :cascade do |t|
    t.bigint "change_request_id", null: false
    t.bigint "actor_id", null: false
    t.string "operation", null: false
    t.text "evidence", null: false
    t.jsonb "details", default: {}, null: false
    t.datetime "occurred_at", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["actor_id"], name: "index_change_implementation_records_on_actor_id"
    t.index ["change_request_id", "occurred_at"], name: "idx_change_implementation_history"
    t.index ["change_request_id"], name: "index_change_implementation_records_on_change_request_id"
    t.check_constraint "operation::text = ANY (ARRAY['Scheduled'::character varying, 'Rescheduled'::character varying, 'Started'::character varying, 'Completed'::character varying, 'Failed'::character varying, 'RolledBack'::character varying, 'RollbackFailed'::character varying, 'Unscheduled'::character varying]::text[])", name: "chk_change_implementation_operation"
  end

  create_table "change_maintenance_windows", force: :cascade do |t|
    t.string "name", null: false
    t.string "window_type", null: false
    t.datetime "starts_at", null: false
    t.datetime "ends_at", null: false
    t.text "rationale", null: false
    t.bigint "configured_by_id", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["configured_by_id"], name: "index_change_maintenance_windows_on_configured_by_id"
    t.index ["window_type", "starts_at", "ends_at"], name: "idx_change_window_period"
    t.check_constraint "ends_at > starts_at", name: "chk_change_window_period"
    t.check_constraint "window_type::text = ANY (ARRAY['Maintenance'::character varying, 'Blackout'::character varying]::text[])", name: "chk_change_window_type"
  end

  create_table "change_plans", force: :cascade do |t|
    t.bigint "change_request_id", null: false
    t.text "implementation_plan", null: false
    t.text "test_plan", null: false
    t.text "rollback_plan", null: false
    t.text "success_criteria", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["change_request_id"], name: "index_change_plans_on_change_request_id", unique: true
  end

  create_table "change_requests", force: :cascade do |t|
    t.string "change_number", null: false
    t.string "title", limit: 200, null: false
    t.text "description", null: false
    t.string "change_type", default: "Normal", null: false
    t.string "status", default: "Draft", null: false
    t.string "risk_level", default: "Unassessed", null: false
    t.bigint "requested_by_id", null: false
    t.bigint "approved_by_id"
    t.bigint "cmdb_business_service_id"
    t.datetime "submitted_at"
    t.datetime "approved_at"
    t.datetime "planned_start_at"
    t.datetime "planned_end_at"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.bigint "change_maintenance_window_id"
    t.index ["approved_by_id"], name: "index_change_requests_on_approved_by_id"
    t.index ["change_maintenance_window_id"], name: "index_change_requests_on_change_maintenance_window_id"
    t.index ["change_number"], name: "index_change_requests_on_change_number", unique: true
    t.index ["cmdb_business_service_id"], name: "index_change_requests_on_cmdb_business_service_id"
    t.index ["requested_by_id"], name: "index_change_requests_on_requested_by_id"
    t.index ["status", "change_type"], name: "index_change_requests_on_status_and_change_type"
    t.check_constraint "(status::text <> ALL (ARRAY['Authorised'::character varying, 'Scheduled'::character varying, 'Implementing'::character varying, 'Implemented'::character varying, 'Failed'::character varying, 'RolledBack'::character varying]::text[])) OR approved_by_id IS NOT NULL AND approved_at IS NOT NULL", name: "chk_change_approval_evidence"
    t.check_constraint "(status::text <> ALL (ARRAY['Scheduled'::character varying, 'Implementing'::character varying, 'Implemented'::character varying, 'Failed'::character varying, 'RolledBack'::character varying]::text[])) OR planned_start_at IS NOT NULL AND planned_end_at IS NOT NULL AND change_maintenance_window_id IS NOT NULL", name: "chk_change_schedule_evidence"
    t.check_constraint "approved_by_id IS NULL OR approved_by_id <> requested_by_id", name: "chk_change_independent_approval"
    t.check_constraint "change_type::text = ANY (ARRAY['Standard'::character varying, 'Normal'::character varying, 'Emergency'::character varying]::text[])", name: "chk_change_request_type"
    t.check_constraint "planned_end_at IS NULL OR planned_start_at IS NOT NULL AND planned_end_at > planned_start_at", name: "chk_change_planned_window"
    t.check_constraint "risk_level::text = ANY (ARRAY['Unassessed'::character varying, 'Low'::character varying, 'Medium'::character varying, 'High'::character varying, 'Critical'::character varying]::text[])", name: "chk_change_request_risk"
    t.check_constraint "status::text = ANY (ARRAY['Draft'::character varying, 'Submitted'::character varying, 'UnderReview'::character varying, 'Authorised'::character varying, 'Rejected'::character varying, 'Cancelled'::character varying, 'Scheduled'::character varying, 'Implementing'::character varying, 'Implemented'::character varying, 'Failed'::character varying, 'RolledBack'::character varying]::text[])", name: "chk_change_request_status"
  end

  create_table "change_risk_assessments", force: :cascade do |t|
    t.bigint "change_request_id", null: false
    t.bigint "assessed_by_id", null: false
    t.integer "likelihood", null: false
    t.integer "impact", null: false
    t.integer "score", null: false
    t.string "risk_level", null: false
    t.text "rationale", null: false
    t.text "mitigation", null: false
    t.jsonb "impact_evidence", default: {}, null: false
    t.datetime "assessed_at", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["assessed_by_id"], name: "index_change_risk_assessments_on_assessed_by_id"
    t.index ["change_request_id"], name: "index_change_risk_assessments_on_change_request_id", unique: true
    t.check_constraint "likelihood >= 1 AND likelihood <= 5 AND impact >= 1 AND impact <= 5", name: "chk_change_risk_dimensions"
    t.check_constraint "risk_level::text =\nCASE\n    WHEN score >= 20 THEN 'Critical'::text\n    WHEN score >= 12 THEN 'High'::text\n    WHEN score >= 5 THEN 'Medium'::text\n    ELSE 'Low'::text\nEND", name: "chk_change_risk_classification"
    t.check_constraint "score = (likelihood * impact)", name: "chk_change_risk_score"
  end

  create_table "change_ticket_links", force: :cascade do |t|
    t.bigint "change_request_id", null: false
    t.bigint "itsm_ticket_id", null: false
    t.text "description", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["change_request_id", "itsm_ticket_id"], name: "idx_change_unique_ticket", unique: true
    t.index ["change_request_id"], name: "index_change_ticket_links_on_change_request_id"
    t.index ["itsm_ticket_id"], name: "index_change_ticket_links_on_itsm_ticket_id"
  end

  create_table "cmdb_business_services", force: :cascade do |t|
    t.string "service_identifier", null: false
    t.string "name", null: false
    t.string "status", default: "Active", null: false
    t.string "criticality", default: "Unknown", null: false
    t.string "business_owner"
    t.string "technical_owner"
    t.string "support_group"
    t.text "description"
    t.integer "recovery_time_minutes"
    t.integer "recovery_point_minutes"
    t.jsonb "metadata", default: {}, null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["service_identifier"], name: "index_cmdb_business_services_on_service_identifier", unique: true
    t.check_constraint "(recovery_time_minutes IS NULL OR recovery_time_minutes >= 0) AND (recovery_point_minutes IS NULL OR recovery_point_minutes >= 0)", name: "cmdb_service_valid_recovery_objectives"
  end

  create_table "cmdb_ci_types", force: :cascade do |t|
    t.string "code", null: false
    t.string "name", null: false
    t.string "category", null: false
    t.text "description"
    t.boolean "active", default: true, null: false
    t.jsonb "metadata", default: {}, null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["category", "active"], name: "index_cmdb_ci_types_on_category_and_active"
    t.index ["code"], name: "index_cmdb_ci_types_on_code", unique: true
  end

  create_table "cmdb_configuration_items", force: :cascade do |t|
    t.bigint "cmdb_ci_type_id", null: false
    t.string "ci_identifier", null: false
    t.string "name", null: false
    t.string "canonical_key", null: false
    t.string "status", default: "Active", null: false
    t.string "environment", default: "Unknown", null: false
    t.string "criticality", default: "Unknown", null: false
    t.string "management_source", default: "Manual", null: false
    t.string "fqdn"
    t.string "location"
    t.string "owner"
    t.string "support_group"
    t.text "description"
    t.datetime "first_discovered_at"
    t.datetime "last_discovered_at"
    t.datetime "retired_at"
    t.jsonb "properties", default: {}, null: false
    t.jsonb "metadata", default: {}, null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["canonical_key"], name: "index_cmdb_configuration_items_on_canonical_key", unique: true
    t.index ["ci_identifier"], name: "index_cmdb_configuration_items_on_ci_identifier", unique: true
    t.index ["cmdb_ci_type_id"], name: "index_cmdb_configuration_items_on_cmdb_ci_type_id"
    t.index ["criticality"], name: "index_cmdb_configuration_items_on_criticality"
    t.index ["fqdn"], name: "index_cmdb_configuration_items_on_fqdn"
    t.index ["name"], name: "index_cmdb_configuration_items_on_name"
    t.index ["status"], name: "index_cmdb_configuration_items_on_status"
    t.check_constraint "status::text = ANY (ARRAY['Planned'::character varying, 'Active'::character varying, 'Inactive'::character varying, 'Retired'::character varying, 'Unknown'::character varying]::text[])", name: "cmdb_ci_valid_status"
  end

  create_table "cmdb_governance_events", force: :cascade do |t|
    t.bigint "actor_id", null: false
    t.string "subject_type", null: false
    t.bigint "subject_id", null: false
    t.string "action", null: false
    t.text "rationale", null: false
    t.jsonb "previous_values", default: {}, null: false
    t.jsonb "new_values", default: {}, null: false
    t.datetime "occurred_at", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["action"], name: "index_cmdb_governance_events_on_action"
    t.index ["actor_id"], name: "index_cmdb_governance_events_on_actor_id"
    t.index ["occurred_at"], name: "index_cmdb_governance_events_on_occurred_at"
    t.index ["subject_type", "subject_id"], name: "idx_cmdb_governance_subject"
    t.check_constraint "subject_id > 0", name: "chk_cmdb_governance_subject_id"
    t.check_constraint "subject_type::text = ANY (ARRAY['CmdbConfigurationItem'::character varying, 'CmdbBusinessService'::character varying, 'CmdbServiceDependency'::character varying]::text[])", name: "chk_cmdb_governance_subject_type"
  end

  create_table "cmdb_lifecycle_events", force: :cascade do |t|
    t.bigint "cmdb_configuration_item_id", null: false
    t.bigint "actor_id"
    t.string "event_type", null: false
    t.string "previous_status"
    t.string "new_status"
    t.datetime "occurred_at", null: false
    t.text "description"
    t.jsonb "details", default: {}, null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["actor_id"], name: "index_cmdb_lifecycle_events_on_actor_id"
    t.index ["cmdb_configuration_item_id", "occurred_at"], name: "idx_cmdb_lifecycle_chronology"
    t.index ["cmdb_configuration_item_id"], name: "index_cmdb_lifecycle_events_on_cmdb_configuration_item_id"
  end

  create_table "cmdb_reconciliation_events", force: :cascade do |t|
    t.bigint "cmdb_reconciliation_run_id", null: false
    t.bigint "cmdb_configuration_item_id"
    t.string "severity", default: "Information", null: false
    t.string "event_type", null: false
    t.string "source_record_type"
    t.bigint "source_record_id"
    t.text "message", null: false
    t.datetime "occurred_at", null: false
    t.jsonb "details", default: {}, null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["cmdb_configuration_item_id"], name: "index_cmdb_reconciliation_events_on_cmdb_configuration_item_id"
    t.index ["cmdb_reconciliation_run_id", "occurred_at"], name: "idx_cmdb_reconciliation_chronology"
    t.index ["cmdb_reconciliation_run_id"], name: "index_cmdb_reconciliation_events_on_cmdb_reconciliation_run_id"
  end

  create_table "cmdb_reconciliation_runs", force: :cascade do |t|
    t.string "execution_identifier", null: false
    t.string "source_system", null: false
    t.string "status", default: "Pending", null: false
    t.string "trigger_type", default: "Manual", null: false
    t.bigint "initiated_by_id"
    t.datetime "started_at"
    t.datetime "completed_at"
    t.integer "records_examined", default: 0, null: false
    t.integer "records_created", default: 0, null: false
    t.integer "records_updated", default: 0, null: false
    t.integer "records_unchanged", default: 0, null: false
    t.integer "records_skipped", default: 0, null: false
    t.integer "records_failed", default: 0, null: false
    t.text "summary"
    t.jsonb "metadata", default: {}, null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["execution_identifier"], name: "index_cmdb_reconciliation_runs_on_execution_identifier", unique: true
    t.index ["initiated_by_id"], name: "index_cmdb_reconciliation_runs_on_initiated_by_id"
    t.index ["source_system", "status"], name: "index_cmdb_reconciliation_runs_on_source_system_and_status"
    t.check_constraint "records_examined >= 0 AND records_created >= 0 AND records_updated >= 0 AND records_unchanged >= 0 AND records_skipped >= 0 AND records_failed >= 0", name: "cmdb_run_nonnegative_counters"
    t.check_constraint "status::text = ANY (ARRAY['Pending'::character varying, 'Running'::character varying, 'Successful'::character varying, 'Partial'::character varying, 'Failed'::character varying, 'Cancelled'::character varying]::text[])", name: "cmdb_run_valid_status"
  end

  create_table "cmdb_relationship_types", force: :cascade do |t|
    t.string "code", null: false
    t.string "name", null: false
    t.string "inverse_name", null: false
    t.text "description"
    t.boolean "active", default: true, null: false
    t.boolean "directional", default: true, null: false
    t.jsonb "metadata", default: {}, null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["code"], name: "index_cmdb_relationship_types_on_code", unique: true
  end

  create_table "cmdb_relationships", force: :cascade do |t|
    t.bigint "cmdb_relationship_type_id", null: false
    t.bigint "source_ci_id", null: false
    t.bigint "target_ci_id", null: false
    t.string "status", default: "Active", null: false
    t.string "source_system", default: "Manual", null: false
    t.datetime "first_observed_at"
    t.datetime "last_observed_at"
    t.text "description"
    t.jsonb "metadata", default: {}, null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["cmdb_relationship_type_id"], name: "index_cmdb_relationships_on_cmdb_relationship_type_id"
    t.index ["source_ci_id", "target_ci_id", "cmdb_relationship_type_id"], name: "idx_cmdb_relationship_identity", unique: true
    t.index ["source_ci_id"], name: "index_cmdb_relationships_on_source_ci_id"
    t.index ["target_ci_id"], name: "index_cmdb_relationships_on_target_ci_id"
    t.check_constraint "source_ci_id <> target_ci_id", name: "cmdb_relationship_no_self_reference"
  end

  create_table "cmdb_resource_collector_scopes", force: :cascade do |t|
    t.bigint "enterprise_collector_target_id", null: false
    t.bigint "cmdb_configuration_item_id", null: false
    t.bigint "cmdb_source_reference_id", null: false
    t.bigint "registered_by_id", null: false
    t.bigint "approved_by_id"
    t.string "status", default: "Pending", null: false
    t.text "rationale", null: false
    t.datetime "approved_at"
    t.datetime "revoked_at"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["approved_by_id"], name: "index_cmdb_resource_collector_scopes_on_approved_by_id"
    t.index ["cmdb_configuration_item_id"], name: "idx_crcs_configuration_item"
    t.index ["cmdb_source_reference_id"], name: "idx_crcs_source_reference"
    t.index ["enterprise_collector_target_id", "cmdb_source_reference_id"], name: "uidx_crcs_target_reference", unique: true
    t.index ["enterprise_collector_target_id"], name: "idx_crcs_collector_target"
    t.index ["registered_by_id"], name: "index_cmdb_resource_collector_scopes_on_registered_by_id"
    t.check_constraint "status::text <> 'Active'::text OR approved_by_id IS NOT NULL AND approved_at IS NOT NULL AND approved_by_id <> registered_by_id AND revoked_at IS NULL", name: "chk_crcs_independent_approval"
    t.check_constraint "status::text <> 'Revoked'::text OR revoked_at IS NOT NULL", name: "chk_crcs_revocation"
    t.check_constraint "status::text = ANY (ARRAY['Pending'::character varying, 'Active'::character varying, 'Revoked'::character varying]::text[])", name: "chk_crcs_status"
  end

  create_table "cmdb_resource_evidence_executions", force: :cascade do |t|
    t.bigint "enterprise_monitoring_collector_id", null: false
    t.bigint "enterprise_monitoring_target_id", null: false
    t.bigint "submitted_by_id", null: false
    t.string "execution_identifier", null: false
    t.string "source_sha256", limit: 64, null: false
    t.string "platform", null: false
    t.integer "schema_version", null: false
    t.datetime "observed_at", null: false
    t.datetime "received_at", null: false
    t.integer "observation_count", null: false
    t.text "raw_content", null: false
    t.string "signature", limit: 64, null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["enterprise_monitoring_collector_id", "execution_identifier"], name: "uidx_cree_collector_execution", unique: true
    t.index ["enterprise_monitoring_collector_id"], name: "idx_cree_collector"
    t.index ["enterprise_monitoring_target_id"], name: "idx_cree_target"
    t.index ["submitted_by_id"], name: "index_cmdb_resource_evidence_executions_on_submitted_by_id"
    t.check_constraint "observation_count > 0", name: "chk_cree_observation_count"
    t.check_constraint "observed_at <= received_at", name: "chk_cree_observation_timestamp"
    t.check_constraint "source_sha256::text ~ '^[0-9a-f]{64}$'::text", name: "chk_cree_source_digest"
  end

  create_table "cmdb_resource_evidence_observations", force: :cascade do |t|
    t.bigint "cmdb_resource_evidence_execution_id", null: false
    t.bigint "cmdb_resource_collector_scope_id", null: false
    t.bigint "cmdb_configuration_item_id", null: false
    t.bigint "cmdb_source_reference_id", null: false
    t.string "source_record_type", null: false
    t.string "external_identifier", null: false
    t.string "canonical_key", null: false
    t.datetime "observed_at", null: false
    t.jsonb "observation", default: {}, null: false
    t.string "verification_status", default: "AuthenticatedPendingVerification", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["cmdb_configuration_item_id"], name: "idx_creo_configuration_item"
    t.index ["cmdb_resource_collector_scope_id"], name: "idx_creo_scope"
    t.index ["cmdb_resource_evidence_execution_id", "cmdb_source_reference_id"], name: "uidx_creo_execution_reference", unique: true
    t.index ["cmdb_resource_evidence_execution_id"], name: "idx_creo_execution"
    t.index ["cmdb_source_reference_id"], name: "idx_creo_source_reference"
    t.check_constraint "verification_status::text = 'AuthenticatedPendingVerification'::text", name: "chk_creo_initial_verification_status"
  end

  create_table "cmdb_service_dependencies", force: :cascade do |t|
    t.bigint "cmdb_business_service_id", null: false
    t.bigint "cmdb_configuration_item_id", null: false
    t.string "dependency_type", default: "Required", null: false
    t.string "status", default: "Active", null: false
    t.text "description"
    t.jsonb "metadata", default: {}, null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["cmdb_business_service_id", "cmdb_configuration_item_id"], name: "idx_cmdb_service_dependency_identity", unique: true
    t.index ["cmdb_business_service_id"], name: "index_cmdb_service_dependencies_on_cmdb_business_service_id"
    t.index ["cmdb_configuration_item_id"], name: "index_cmdb_service_dependencies_on_cmdb_configuration_item_id"
  end

  create_table "cmdb_source_references", force: :cascade do |t|
    t.bigint "cmdb_configuration_item_id", null: false
    t.string "source_system", null: false
    t.string "source_record_type", null: false
    t.bigint "source_record_id", null: false
    t.string "external_identifier"
    t.string "status", default: "Active", null: false
    t.datetime "first_seen_at", null: false
    t.datetime "last_seen_at", null: false
    t.bigint "last_reconciliation_run_id"
    t.jsonb "metadata", default: {}, null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["cmdb_configuration_item_id"], name: "index_cmdb_source_references_on_cmdb_configuration_item_id"
    t.index ["last_reconciliation_run_id"], name: "index_cmdb_source_references_on_last_reconciliation_run_id"
    t.index ["source_system", "source_record_type", "source_record_id"], name: "idx_cmdb_source_identity", unique: true
    t.check_constraint "source_record_id > 0", name: "cmdb_source_positive_id"
  end

  create_table "corporate_announcement_events", force: :cascade do |t|
    t.bigint "corporate_announcement_id", null: false
    t.bigint "actor_id", null: false
    t.integer "revision", null: false
    t.string "action", null: false
    t.jsonb "snapshot", null: false
    t.datetime "created_at", null: false
    t.index ["actor_id"], name: "index_corporate_announcement_events_on_actor_id"
    t.index ["corporate_announcement_id", "revision"], name: "idx_ca_event_revision", unique: true
  end

  create_table "corporate_announcement_receipts", force: :cascade do |t|
    t.bigint "corporate_announcement_id", null: false
    t.bigint "user_id", null: false
    t.integer "revision", null: false
    t.datetime "created_at", null: false
    t.index ["corporate_announcement_id", "revision", "user_id"], name: "idx_ca_receipt", unique: true
    t.index ["user_id"], name: "index_corporate_announcement_receipts_on_user_id"
  end

  create_table "corporate_announcements", force: :cascade do |t|
    t.string "title", limit: 150, null: false
    t.text "body", null: false
    t.string "category", null: false
    t.string "priority", default: "Normal", null: false
    t.string "audience", default: "everyone", null: false
    t.boolean "requires_acknowledgement", default: false, null: false
    t.datetime "published_at"
    t.datetime "expires_at"
    t.datetime "archived_at"
    t.integer "lock_version", default: 0, null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["archived_at", "audience", "published_at"], name: "idx_ca_visibility"
    t.check_constraint "expires_at IS NULL OR published_at IS NULL OR expires_at > published_at", name: "chk_ca_window"
    t.check_constraint "priority::text = ANY (ARRAY['Normal'::character varying, 'Important'::character varying, 'Urgent'::character varying, 'Critical'::character varying]::text[])", name: "chk_ca_priority"
  end

  create_table "cyber_assessment_events", force: :cascade do |t|
    t.bigint "cyber_scanner_id", null: false
    t.bigint "cyber_assessment_run_id"
    t.bigint "actor_id", null: false
    t.string "action", null: false
    t.text "rationale", null: false
    t.jsonb "details", default: {}, null: false
    t.datetime "occurred_at", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["actor_id"], name: "index_cyber_assessment_events_on_actor_id"
    t.index ["cyber_assessment_run_id"], name: "index_cyber_assessment_events_on_cyber_assessment_run_id"
    t.index ["cyber_scanner_id"], name: "index_cyber_assessment_events_on_cyber_scanner_id"
  end

  create_table "cyber_assessment_runs", force: :cascade do |t|
    t.bigint "cyber_scanner_id", null: false
    t.bigint "imported_by_id", null: false
    t.string "execution_id", null: false
    t.string "source_sha256", null: false
    t.string "status", null: false
    t.datetime "assessed_at", null: false
    t.datetime "imported_at", null: false
    t.integer "observation_count", default: 0, null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["cyber_scanner_id", "execution_id"], name: "idx_cyber_assessment_execution", unique: true
    t.index ["cyber_scanner_id", "source_sha256"], name: "idx_cyber_assessment_digest", unique: true
    t.index ["cyber_scanner_id"], name: "index_cyber_assessment_runs_on_cyber_scanner_id"
    t.index ["imported_by_id"], name: "index_cyber_assessment_runs_on_imported_by_id"
    t.check_constraint "observation_count >= 0", name: "cyber_assessment_count"
    t.check_constraint "status::text = ANY (ARRAY['Imported'::character varying, 'Partial'::character varying]::text[])", name: "cyber_assessment_status"
  end

  create_table "cyber_compliance_events", force: :cascade do |t|
    t.bigint "cyber_security_baseline_id", null: false
    t.bigint "cyber_compliance_result_id"
    t.bigint "cyber_finding_id"
    t.bigint "actor_id", null: false
    t.string "action", null: false
    t.text "rationale", null: false
    t.datetime "occurred_at", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["actor_id"], name: "index_cyber_compliance_events_on_actor_id"
    t.index ["cyber_compliance_result_id"], name: "idx_cyber_event_result"
    t.index ["cyber_compliance_result_id"], name: "idx_cyber_result_registered_finding", unique: true, where: "((action)::text = 'FindingRegistered'::text)"
    t.index ["cyber_finding_id"], name: "index_cyber_compliance_events_on_cyber_finding_id"
    t.index ["cyber_security_baseline_id"], name: "idx_cyber_event_baseline"
  end

  create_table "cyber_compliance_results", force: :cascade do |t|
    t.bigint "cyber_compliance_run_id", null: false
    t.bigint "cyber_compliance_rule_id", null: false
    t.bigint "infrastructure_configuration_resource_id", null: false
    t.bigint "cmdb_configuration_item_id"
    t.bigint "infrastructure_configuration_run_id", null: false
    t.string "status", null: false
    t.text "rationale", null: false
    t.jsonb "evidence", default: {}, null: false
    t.datetime "observed_at", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["cmdb_configuration_item_id"], name: "idx_cyber_result_ci"
    t.index ["cyber_compliance_rule_id"], name: "idx_cyber_result_rule"
    t.index ["cyber_compliance_run_id", "cyber_compliance_rule_id", "infrastructure_configuration_resource_id"], name: "idx_cyber_result_unique", unique: true
    t.index ["cyber_compliance_run_id"], name: "idx_cyber_result_run"
    t.index ["infrastructure_configuration_resource_id"], name: "idx_cyber_result_resource"
    t.index ["infrastructure_configuration_run_id"], name: "idx_cyber_result_discovery"
    t.check_constraint "status::text = ANY (ARRAY['Compliant'::character varying, 'NonCompliant'::character varying, 'InsufficientEvidence'::character varying, 'NotApplicable'::character varying, 'Error'::character varying]::text[])", name: "cyber_compliance_result_status"
  end

  create_table "cyber_compliance_rules", force: :cascade do |t|
    t.bigint "cyber_security_baseline_id", null: false
    t.string "code", null: false
    t.string "title", null: false
    t.string "resource_type", null: false
    t.string "property_path", null: false
    t.string "operator", null: false
    t.jsonb "expected_value", null: false
    t.string "severity", null: false
    t.text "remediation_guidance", null: false
    t.integer "maximum_age_days", default: 30, null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["cyber_security_baseline_id", "code"], name: "idx_cyber_rule_code", unique: true
    t.index ["cyber_security_baseline_id"], name: "idx_cyber_rule_baseline"
    t.check_constraint "maximum_age_days >= 1 AND maximum_age_days <= 365", name: "cyber_rule_evidence_age"
    t.check_constraint "operator::text = ANY (ARRAY['Equals'::character varying, 'NotEquals'::character varying]::text[])", name: "cyber_rule_operator"
    t.check_constraint "severity::text = ANY (ARRAY['Low'::character varying, 'Medium'::character varying, 'High'::character varying, 'Critical'::character varying]::text[])", name: "cyber_rule_severity"
  end

  create_table "cyber_compliance_runs", force: :cascade do |t|
    t.bigint "cyber_security_baseline_id", null: false
    t.bigint "assessed_by_id", null: false
    t.datetime "assessed_at", null: false
    t.integer "result_count", default: 0, null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["assessed_by_id"], name: "index_cyber_compliance_runs_on_assessed_by_id"
    t.index ["cyber_security_baseline_id"], name: "idx_cyber_compliance_run_baseline"
  end

  create_table "cyber_finding_events", force: :cascade do |t|
    t.bigint "cyber_finding_id", null: false
    t.bigint "actor_id", null: false
    t.string "action", null: false
    t.text "rationale", null: false
    t.jsonb "previous_values", default: {}, null: false
    t.jsonb "new_values", default: {}, null: false
    t.datetime "occurred_at", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["actor_id"], name: "index_cyber_finding_events_on_actor_id"
    t.index ["cyber_finding_id"], name: "index_cyber_finding_events_on_cyber_finding_id"
  end

  create_table "cyber_finding_links", force: :cascade do |t|
    t.bigint "cyber_finding_id", null: false
    t.string "target_type", null: false
    t.bigint "target_id", null: false
    t.bigint "linked_by_id", null: false
    t.text "rationale", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["cyber_finding_id", "target_type", "target_id"], name: "idx_cyber_unique_enterprise_link", unique: true
    t.index ["cyber_finding_id"], name: "index_cyber_finding_links_on_cyber_finding_id"
    t.index ["linked_by_id"], name: "index_cyber_finding_links_on_linked_by_id"
    t.index ["target_type", "target_id"], name: "index_cyber_finding_links_on_target"
    t.check_constraint "target_type::text = ANY (ARRAY['ItsmTicket'::character varying, 'ChangeRequest'::character varying, 'GrcRisk'::character varying]::text[])", name: "cyber_link_target_type"
  end

  create_table "cyber_findings", force: :cascade do |t|
    t.bigint "cyber_vulnerability_id", null: false
    t.bigint "cmdb_configuration_item_id", null: false
    t.bigint "owner_id", null: false
    t.bigint "registered_by_id", null: false
    t.string "finding_number", null: false
    t.string "priority", null: false
    t.string "status", default: "Identified", null: false
    t.text "evidence", null: false
    t.datetime "identified_at", null: false
    t.datetime "due_at", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.text "remediation_evidence"
    t.datetime "remediation_submitted_at"
    t.bigint "remediation_submitted_by_id"
    t.datetime "closed_at"
    t.bigint "closed_by_id"
    t.integer "recurrence_count", default: 0, null: false
    t.datetime "exception_requested_at"
    t.text "exception_request_rationale"
    t.index ["closed_by_id"], name: "index_cyber_findings_on_closed_by_id"
    t.index ["cmdb_configuration_item_id"], name: "index_cyber_findings_on_cmdb_configuration_item_id"
    t.index ["cyber_vulnerability_id", "cmdb_configuration_item_id"], name: "idx_cyber_findings_unique_exposure", unique: true
    t.index ["cyber_vulnerability_id"], name: "index_cyber_findings_on_cyber_vulnerability_id"
    t.index ["finding_number"], name: "index_cyber_findings_on_finding_number", unique: true
    t.index ["owner_id"], name: "index_cyber_findings_on_owner_id"
    t.index ["registered_by_id"], name: "index_cyber_findings_on_registered_by_id"
    t.index ["remediation_submitted_by_id"], name: "index_cyber_findings_on_remediation_submitted_by_id"
    t.index ["status", "due_at"], name: "index_cyber_findings_on_status_and_due_at"
    t.check_constraint "priority::text = ANY (ARRAY['Low'::character varying, 'Medium'::character varying, 'High'::character varying, 'Critical'::character varying]::text[])", name: "cyber_finding_priority"
    t.check_constraint "recurrence_count >= 0", name: "cyber_recurrence_nonnegative"
    t.check_constraint "status::text <> 'PendingRetest'::text OR remediation_submitted_at IS NOT NULL AND remediation_submitted_by_id IS NOT NULL AND remediation_evidence IS NOT NULL", name: "cyber_retest_evidence"
    t.check_constraint "status::text = 'Closed'::text AND closed_at IS NOT NULL AND closed_by_id IS NOT NULL OR status::text <> 'Closed'::text AND closed_at IS NULL AND closed_by_id IS NULL", name: "cyber_closure_evidence"
    t.check_constraint "status::text = ANY (ARRAY['Identified'::character varying, 'Confirmed'::character varying, 'Remediation'::character varying, 'PendingRetest'::character varying, 'Closed'::character varying]::text[])", name: "cyber_finding_status"
  end

  create_table "cyber_incident_events", force: :cascade do |t|
    t.bigint "cyber_incident_id", null: false
    t.bigint "actor_id", null: false
    t.string "action", null: false
    t.string "previous_status"
    t.string "new_status"
    t.text "rationale", null: false
    t.datetime "occurred_at", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["actor_id"], name: "index_cyber_incident_events_on_actor_id"
    t.index ["cyber_incident_id"], name: "index_cyber_incident_events_on_cyber_incident_id"
  end

  create_table "cyber_incident_evidences", force: :cascade do |t|
    t.bigint "cyber_incident_id", null: false
    t.bigint "recorded_by_id", null: false
    t.string "category", null: false
    t.string "title", null: false
    t.text "content", null: false
    t.string "content_sha256", null: false
    t.datetime "recorded_at", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["cyber_incident_id"], name: "index_cyber_incident_evidences_on_cyber_incident_id"
    t.index ["recorded_by_id"], name: "index_cyber_incident_evidences_on_recorded_by_id"
  end

  create_table "cyber_incident_links", force: :cascade do |t|
    t.bigint "cyber_incident_id", null: false
    t.string "target_type", null: false
    t.bigint "target_id", null: false
    t.bigint "linked_by_id", null: false
    t.text "rationale", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["cyber_incident_id", "target_type", "target_id"], name: "idx_cyber_incident_unique_link", unique: true
    t.index ["cyber_incident_id"], name: "index_cyber_incident_links_on_cyber_incident_id"
    t.index ["linked_by_id"], name: "index_cyber_incident_links_on_linked_by_id"
    t.index ["target_type", "target_id"], name: "index_cyber_incident_links_on_target"
    t.check_constraint "target_type::text = ANY (ARRAY['CmdbConfigurationItem'::character varying, 'CyberFinding'::character varying, 'ItsmTicket'::character varying, 'ChangeRequest'::character varying, 'GrcRisk'::character varying]::text[])", name: "cyber_incident_link_type"
  end

  create_table "cyber_incidents", force: :cascade do |t|
    t.string "incident_number", null: false
    t.string "title", null: false
    t.text "description", null: false
    t.string "category", null: false
    t.string "severity", null: false
    t.string "status", default: "Reported", null: false
    t.text "business_impact", null: false
    t.bigint "registered_by_id", null: false
    t.bigint "owner_id", null: false
    t.bigint "closed_by_id"
    t.datetime "detected_at", null: false
    t.datetime "reported_at", null: false
    t.datetime "closed_at"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["closed_by_id"], name: "index_cyber_incidents_on_closed_by_id"
    t.index ["incident_number"], name: "index_cyber_incidents_on_incident_number", unique: true
    t.index ["owner_id"], name: "index_cyber_incidents_on_owner_id"
    t.index ["registered_by_id"], name: "index_cyber_incidents_on_registered_by_id"
    t.index ["status", "severity"], name: "index_cyber_incidents_on_status_and_severity"
    t.check_constraint "detected_at <= reported_at", name: "cyber_incident_chronology"
    t.check_constraint "severity::text = ANY (ARRAY['Low'::character varying, 'Medium'::character varying, 'High'::character varying, 'Critical'::character varying]::text[])", name: "cyber_incident_severity"
    t.check_constraint "status::text = 'Closed'::text AND closed_at IS NOT NULL AND closed_by_id IS NOT NULL AND closed_by_id <> owner_id AND closed_by_id <> registered_by_id OR status::text <> 'Closed'::text AND closed_at IS NULL AND closed_by_id IS NULL", name: "cyber_incident_independent_closure"
    t.check_constraint "status::text = ANY (ARRAY['Reported'::character varying, 'Triaged'::character varying, 'Investigating'::character varying, 'Contained'::character varying, 'Eradicated'::character varying, 'Recovered'::character varying, 'UnderReview'::character varying, 'Closed'::character varying]::text[])", name: "cyber_incident_status"
  end

  create_table "cyber_observation_resolutions", force: :cascade do |t|
    t.bigint "cyber_security_observation_id", null: false
    t.bigint "cmdb_configuration_item_id"
    t.bigint "cyber_finding_id"
    t.bigint "resolved_by_id", null: false
    t.string "status", null: false
    t.text "rationale", null: false
    t.datetime "resolved_at", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["cmdb_configuration_item_id"], name: "idx_on_cmdb_configuration_item_id_31096d6085"
    t.index ["cyber_finding_id"], name: "index_cyber_observation_resolutions_on_cyber_finding_id"
    t.index ["cyber_security_observation_id"], name: "idx_cyber_resolution_observation"
    t.index ["resolved_by_id"], name: "index_cyber_observation_resolutions_on_resolved_by_id"
    t.check_constraint "(status::text <> ALL (ARRAY['Registered'::character varying, 'Existing'::character varying, 'Recurrence'::character varying]::text[])) OR cyber_finding_id IS NOT NULL AND cmdb_configuration_item_id IS NOT NULL", name: "cyber_resolution_finding_required"
    t.check_constraint "status::text = ANY (ARRAY['Matched'::character varying, 'Unmatched'::character varying, 'Ambiguous'::character varying, 'OutOfScope'::character varying, 'Registered'::character varying, 'Existing'::character varying, 'Recurrence'::character varying]::text[])", name: "cyber_resolution_status"
  end

  create_table "cyber_patch_campaigns", force: :cascade do |t|
    t.string "campaign_number", null: false
    t.string "title", null: false
    t.text "description", null: false
    t.string "status", default: "Draft", null: false
    t.bigint "owner_id", null: false
    t.bigint "registered_by_id", null: false
    t.bigint "approved_by_id"
    t.bigint "closed_by_id"
    t.datetime "due_at", null: false
    t.datetime "approved_at"
    t.datetime "closed_at"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["approved_by_id"], name: "index_cyber_patch_campaigns_on_approved_by_id"
    t.index ["campaign_number"], name: "index_cyber_patch_campaigns_on_campaign_number", unique: true
    t.index ["closed_by_id"], name: "index_cyber_patch_campaigns_on_closed_by_id"
    t.index ["owner_id"], name: "index_cyber_patch_campaigns_on_owner_id"
    t.index ["registered_by_id"], name: "index_cyber_patch_campaigns_on_registered_by_id"
    t.check_constraint "status::text = 'Closed'::text AND closed_at IS NOT NULL AND closed_by_id IS NOT NULL AND closed_by_id <> owner_id AND closed_by_id <> registered_by_id OR status::text <> 'Closed'::text AND closed_at IS NULL AND closed_by_id IS NULL", name: "cyber_patch_campaign_closure"
    t.check_constraint "status::text = 'Draft'::text AND approved_by_id IS NULL AND approved_at IS NULL OR (status::text = ANY (ARRAY['Approved'::character varying, 'Closed'::character varying]::text[])) AND approved_by_id IS NOT NULL AND approved_at IS NOT NULL AND approved_by_id <> owner_id AND approved_by_id <> registered_by_id", name: "cyber_patch_campaign_approval"
    t.check_constraint "status::text = ANY (ARRAY['Draft'::character varying, 'Approved'::character varying, 'Closed'::character varying]::text[])", name: "cyber_patch_campaign_status"
  end

  create_table "cyber_patch_events", force: :cascade do |t|
    t.bigint "cyber_patch_exposure_id"
    t.bigint "cyber_patch_campaign_id"
    t.bigint "cyber_patch_id"
    t.bigint "actor_id", null: false
    t.string "action", null: false
    t.text "rationale", null: false
    t.jsonb "details", default: {}, null: false
    t.datetime "occurred_at", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["actor_id"], name: "index_cyber_patch_events_on_actor_id"
    t.index ["cyber_patch_campaign_id"], name: "index_cyber_patch_events_on_cyber_patch_campaign_id"
    t.index ["cyber_patch_exposure_id"], name: "index_cyber_patch_events_on_cyber_patch_exposure_id"
    t.index ["cyber_patch_id"], name: "index_cyber_patch_events_on_cyber_patch_id"
    t.check_constraint "num_nonnulls(cyber_patch_exposure_id, cyber_patch_campaign_id, cyber_patch_id) = 1", name: "cyber_patch_event_subject"
  end

  create_table "cyber_patch_exceptions", force: :cascade do |t|
    t.bigint "cyber_patch_exposure_id", null: false
    t.bigint "requested_by_id", null: false
    t.bigint "approved_by_id"
    t.string "status", default: "Requested", null: false
    t.text "rationale", null: false
    t.text "decision_rationale"
    t.datetime "requested_at", null: false
    t.datetime "approved_at"
    t.datetime "expires_at", null: false
    t.datetime "revoked_at"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["approved_by_id"], name: "index_cyber_patch_exceptions_on_approved_by_id"
    t.index ["cyber_patch_exposure_id"], name: "index_cyber_patch_exceptions_on_cyber_patch_exposure_id"
    t.index ["requested_by_id"], name: "index_cyber_patch_exceptions_on_requested_by_id"
    t.check_constraint "approved_by_id IS NULL OR approved_by_id <> requested_by_id", name: "cyber_patch_exception_independence"
    t.check_constraint "expires_at > requested_at AND expires_at <= (requested_at + 'P90D'::interval)", name: "cyber_patch_exception_duration"
    t.check_constraint "status::text = ANY (ARRAY['Requested'::character varying, 'Approved'::character varying, 'Rejected'::character varying, 'Revoked'::character varying]::text[])", name: "cyber_patch_exception_status"
  end

  create_table "cyber_patch_exposures", force: :cascade do |t|
    t.bigint "cyber_patch_id", null: false
    t.bigint "cmdb_configuration_item_id", null: false
    t.bigint "cyber_patch_campaign_id"
    t.bigint "cyber_finding_id"
    t.bigint "change_request_id"
    t.bigint "owner_id", null: false
    t.bigint "registered_by_id", null: false
    t.bigint "deployed_by_id"
    t.bigint "verified_by_id"
    t.string "status", default: "Missing", null: false
    t.string "priority", null: false
    t.text "evidence", null: false
    t.text "deployment_evidence"
    t.datetime "assessed_at", null: false
    t.datetime "due_at", null: false
    t.datetime "scheduled_at"
    t.datetime "deployed_at"
    t.datetime "verified_at"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["change_request_id"], name: "index_cyber_patch_exposures_on_change_request_id"
    t.index ["cmdb_configuration_item_id"], name: "index_cyber_patch_exposures_on_cmdb_configuration_item_id"
    t.index ["cyber_finding_id"], name: "index_cyber_patch_exposures_on_cyber_finding_id"
    t.index ["cyber_patch_campaign_id"], name: "index_cyber_patch_exposures_on_cyber_patch_campaign_id"
    t.index ["cyber_patch_id", "cmdb_configuration_item_id"], name: "idx_cyber_patch_unique_exposure", unique: true
    t.index ["cyber_patch_id"], name: "index_cyber_patch_exposures_on_cyber_patch_id"
    t.index ["deployed_by_id"], name: "index_cyber_patch_exposures_on_deployed_by_id"
    t.index ["owner_id"], name: "index_cyber_patch_exposures_on_owner_id"
    t.index ["registered_by_id"], name: "index_cyber_patch_exposures_on_registered_by_id"
    t.index ["status", "due_at"], name: "index_cyber_patch_exposures_on_status_and_due_at"
    t.index ["verified_by_id"], name: "index_cyber_patch_exposures_on_verified_by_id"
    t.check_constraint "priority::text = ANY (ARRAY['Low'::character varying, 'Medium'::character varying, 'High'::character varying, 'Critical'::character varying]::text[])", name: "cyber_patch_exposure_priority"
    t.check_constraint "status::text <> 'Verified'::text OR verified_at IS NOT NULL AND verified_by_id IS NOT NULL AND deployed_by_id IS NOT NULL AND verified_by_id <> owner_id AND verified_by_id <> registered_by_id AND verified_by_id <> deployed_by_id", name: "cyber_patch_independent_verification"
    t.check_constraint "status::text = ANY (ARRAY['Missing'::character varying, 'Planned'::character varying, 'Scheduled'::character varying, 'Deployed'::character varying, 'Verified'::character varying]::text[])", name: "cyber_patch_exposure_status"
  end

  create_table "cyber_patch_verifications", force: :cascade do |t|
    t.bigint "cyber_patch_exposure_id", null: false
    t.bigint "verified_by_id", null: false
    t.string "result", null: false
    t.text "evidence", null: false
    t.datetime "verified_at", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["cyber_patch_exposure_id"], name: "index_cyber_patch_verifications_on_cyber_patch_exposure_id"
    t.index ["verified_by_id"], name: "index_cyber_patch_verifications_on_verified_by_id"
    t.check_constraint "result::text = ANY (ARRAY['Passed'::character varying, 'Failed'::character varying]::text[])", name: "cyber_patch_verification_result"
  end

  create_table "cyber_patches", force: :cascade do |t|
    t.string "reference", null: false
    t.string "vendor", null: false
    t.string "product", null: false
    t.string "title", null: false
    t.string "severity", null: false
    t.text "description", null: false
    t.text "applicability", null: false
    t.date "released_on", null: false
    t.bigint "registered_by_id", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["registered_by_id"], name: "index_cyber_patches_on_registered_by_id"
    t.index ["vendor", "reference", "product"], name: "idx_cyber_patch_identity", unique: true
    t.check_constraint "severity::text = ANY (ARRAY['Low'::character varying, 'Medium'::character varying, 'High'::character varying, 'Critical'::character varying]::text[])", name: "cyber_patch_severity"
  end

  create_table "cyber_risk_exceptions", force: :cascade do |t|
    t.bigint "cyber_finding_id", null: false
    t.bigint "requested_by_id", null: false
    t.bigint "approved_by_id", null: false
    t.text "rationale", null: false
    t.datetime "approved_at", null: false
    t.datetime "expires_at", null: false
    t.datetime "revoked_at"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["approved_by_id"], name: "index_cyber_risk_exceptions_on_approved_by_id"
    t.index ["cyber_finding_id"], name: "index_cyber_risk_exceptions_on_cyber_finding_id"
    t.index ["requested_by_id"], name: "index_cyber_risk_exceptions_on_requested_by_id"
    t.check_constraint "expires_at > approved_at AND expires_at <= (approved_at + 'P90D'::interval)", name: "cyber_exception_expiry"
    t.check_constraint "requested_by_id <> approved_by_id", name: "cyber_exception_independence"
  end

  create_table "cyber_scan_targets", force: :cascade do |t|
    t.bigint "cyber_scanner_id", null: false
    t.bigint "cmdb_configuration_item_id", null: false
    t.bigint "authorised_by_id", null: false
    t.text "rationale", null: false
    t.boolean "active", default: true, null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["authorised_by_id"], name: "index_cyber_scan_targets_on_authorised_by_id"
    t.index ["cmdb_configuration_item_id"], name: "index_cyber_scan_targets_on_cmdb_configuration_item_id"
    t.index ["cyber_scanner_id", "cmdb_configuration_item_id"], name: "idx_cyber_scan_target_identity", unique: true
    t.index ["cyber_scanner_id"], name: "index_cyber_scan_targets_on_cyber_scanner_id"
  end

  create_table "cyber_scanners", force: :cascade do |t|
    t.string "code", null: false
    t.string "name", null: false
    t.string "provider", null: false
    t.text "description", null: false
    t.boolean "active", default: false, null: false
    t.bigint "registered_by_id", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["code"], name: "index_cyber_scanners_on_code", unique: true
    t.index ["registered_by_id"], name: "index_cyber_scanners_on_registered_by_id"
  end

  create_table "cyber_security_baselines", force: :cascade do |t|
    t.string "code", null: false
    t.string "name", null: false
    t.integer "version", null: false
    t.text "description", null: false
    t.string "status", default: "Draft", null: false
    t.bigint "registered_by_id", null: false
    t.bigint "approved_by_id"
    t.datetime "approved_at"
    t.text "approval_rationale"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["approved_by_id"], name: "index_cyber_security_baselines_on_approved_by_id"
    t.index ["code", "version"], name: "idx_cyber_baseline_version", unique: true
    t.index ["code"], name: "idx_cyber_baseline_active", unique: true, where: "((status)::text = 'Approved'::text)"
    t.index ["registered_by_id"], name: "index_cyber_security_baselines_on_registered_by_id"
    t.check_constraint "status::text <> 'Approved'::text OR approved_by_id IS NOT NULL AND approved_at IS NOT NULL AND approved_by_id <> registered_by_id", name: "cyber_baseline_independent_approval"
    t.check_constraint "status::text = ANY (ARRAY['Draft'::character varying, 'Approved'::character varying, 'Retired'::character varying]::text[])", name: "cyber_baseline_status"
    t.check_constraint "version > 0", name: "cyber_baseline_version_positive"
  end

  create_table "cyber_security_observations", force: :cascade do |t|
    t.bigint "cyber_assessment_run_id", null: false
    t.string "fingerprint", null: false
    t.string "asset_identity", null: false
    t.string "identity_type", null: false
    t.string "vulnerability_reference", null: false
    t.string "title", null: false
    t.text "description", null: false
    t.text "remediation_guidance", null: false
    t.decimal "cvss_score", precision: 3, scale: 1
    t.text "evidence", null: false
    t.jsonb "source_payload", default: {}, null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["cyber_assessment_run_id", "fingerprint"], name: "idx_cyber_observation_identity", unique: true
    t.index ["cyber_assessment_run_id"], name: "index_cyber_security_observations_on_cyber_assessment_run_id"
    t.check_constraint "cvss_score IS NULL OR cvss_score >= 0::numeric AND cvss_score <= 10::numeric", name: "cyber_observation_cvss"
    t.check_constraint "identity_type::text = ANY (ARRAY['canonical_key'::character varying, 'fqdn'::character varying, 'ci_id'::character varying]::text[])", name: "cyber_observation_identity_type"
  end

  create_table "cyber_verifications", force: :cascade do |t|
    t.bigint "cyber_finding_id", null: false
    t.bigint "verified_by_id", null: false
    t.string "result", null: false
    t.text "evidence", null: false
    t.datetime "verified_at", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["cyber_finding_id"], name: "index_cyber_verifications_on_cyber_finding_id"
    t.index ["verified_by_id"], name: "index_cyber_verifications_on_verified_by_id"
    t.check_constraint "result::text = ANY (ARRAY['Passed'::character varying, 'Failed'::character varying]::text[])", name: "cyber_verification_result"
  end

  create_table "cyber_vulnerabilities", force: :cascade do |t|
    t.string "reference", null: false
    t.string "title", null: false
    t.text "description", null: false
    t.text "remediation_guidance", null: false
    t.decimal "cvss_score", precision: 3, scale: 1
    t.string "severity", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["reference"], name: "index_cyber_vulnerabilities_on_reference", unique: true
    t.check_constraint "cvss_score IS NULL OR cvss_score >= 0::numeric AND cvss_score <= 10::numeric", name: "cyber_vulnerability_cvss_range"
    t.check_constraint "severity::text = ANY (ARRAY['Informational'::character varying, 'Low'::character varying, 'Medium'::character varying, 'High'::character varying, 'Critical'::character varying]::text[])", name: "cyber_vulnerability_severity"
  end

  create_table "directory_configuration_audits", force: :cascade do |t|
    t.bigint "directory_forest_id", null: false
    t.bigint "actor_id", null: false
    t.string "action_name", null: false
    t.jsonb "changeset", default: {}, null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.bigint "directory_domain_id"
    t.index ["directory_domain_id"], name: "index_directory_configuration_audits_on_directory_domain_id"
    t.index ["directory_forest_id"], name: "index_directory_configuration_audits_on_directory_forest_id"
  end

  create_table "directory_discovery_events", force: :cascade do |t|
    t.bigint "directory_discovery_run_id", null: false
    t.bigint "directory_domain_id"
    t.string "severity", default: "Information", null: false
    t.string "event_type", null: false
    t.string "object_type"
    t.string "object_identifier"
    t.text "message", null: false
    t.jsonb "details", default: {}, null: false
    t.datetime "occurred_at", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["directory_discovery_run_id", "occurred_at"], name: "idx_directory_events_run_history"
    t.index ["directory_discovery_run_id"], name: "index_directory_discovery_events_on_directory_discovery_run_id"
    t.index ["directory_domain_id"], name: "index_directory_discovery_events_on_directory_domain_id"
    t.index ["event_type"], name: "index_directory_discovery_events_on_event_type"
    t.index ["occurred_at"], name: "index_directory_discovery_events_on_occurred_at"
    t.index ["severity"], name: "index_directory_discovery_events_on_severity"
    t.check_constraint "event_type::text = ANY (ARRAY['Lifecycle'::character varying, 'Connection'::character varying, 'Discovery'::character varying, 'Creation'::character varying, 'Update'::character varying, 'Unchanged'::character varying, 'Validation'::character varying, 'Failure'::character varying, 'Cancellation'::character varying]::text[])", name: "chk_directory_events_type"
    t.check_constraint "severity::text = ANY (ARRAY['Information'::character varying, 'Success'::character varying, 'Warning'::character varying, 'Error'::character varying]::text[])", name: "chk_directory_events_severity"
  end

  create_table "directory_discovery_runs", force: :cascade do |t|
    t.bigint "directory_forest_id", null: false
    t.bigint "directory_domain_id"
    t.bigint "initiated_by_id"
    t.string "execution_token", limit: 36, null: false
    t.string "discovery_type", default: "Full", null: false
    t.string "trigger_type", default: "Manual", null: false
    t.string "status", default: "Pending", null: false
    t.string "active_job_id"
    t.datetime "started_at"
    t.datetime "completed_at"
    t.datetime "heartbeat_at"
    t.integer "forests_discovered", default: 0, null: false
    t.integer "domains_discovered", default: 0, null: false
    t.integer "domain_controllers_discovered", default: 0, null: false
    t.integer "sites_discovered", default: 0, null: false
    t.integer "trusts_discovered", default: 0, null: false
    t.integer "subnets_discovered", default: 0, null: false
    t.integer "objects_created", default: 0, null: false
    t.integer "objects_updated", default: 0, null: false
    t.integer "objects_unchanged", default: 0, null: false
    t.integer "objects_failed", default: 0, null: false
    t.integer "warning_count", default: 0, null: false
    t.integer "error_count", default: 0, null: false
    t.text "summary"
    t.text "error_message"
    t.text "cancellation_reason"
    t.jsonb "metadata", default: {}, null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.integer "users_discovered", default: 0, null: false
    t.bigint "groups_discovered", default: 0, null: false
    t.bigint "direct_memberships_discovered", default: 0, null: false
    t.bigint "primary_memberships_discovered", default: 0, null: false
    t.bigint "memberships_created", default: 0, null: false
    t.bigint "memberships_updated", default: 0, null: false
    t.bigint "memberships_unchanged", default: 0, null: false
    t.index ["active_job_id"], name: "index_directory_discovery_runs_on_active_job_id"
    t.index ["completed_at"], name: "index_directory_discovery_runs_on_completed_at"
    t.index ["directory_domain_id"], name: "index_directory_discovery_runs_on_directory_domain_id"
    t.index ["directory_forest_id", "created_at"], name: "idx_directory_runs_forest_history"
    t.index ["directory_forest_id"], name: "idx_directory_runs_one_active", unique: true, where: "((status)::text = ANY ((ARRAY['Pending'::character varying, 'Running'::character varying])::text[]))"
    t.index ["directory_forest_id"], name: "index_directory_discovery_runs_on_directory_forest_id"
    t.index ["discovery_type"], name: "index_directory_discovery_runs_on_discovery_type"
    t.index ["execution_token"], name: "index_directory_discovery_runs_on_execution_token", unique: true
    t.index ["heartbeat_at"], name: "index_directory_discovery_runs_on_heartbeat_at"
    t.index ["initiated_by_id"], name: "index_directory_discovery_runs_on_initiated_by_id"
    t.index ["started_at"], name: "index_directory_discovery_runs_on_started_at"
    t.index ["status"], name: "index_directory_discovery_runs_on_status"
    t.index ["trigger_type"], name: "index_directory_discovery_runs_on_trigger_type"
    t.check_constraint "completed_at IS NULL OR started_at IS NULL OR completed_at >= started_at", name: "chk_directory_runs_timestamps"
    t.check_constraint "discovery_type::text = ANY (ARRAY['Full'::character varying, 'Forest'::character varying, 'Domains'::character varying, 'Domain Controllers'::character varying, 'Sites'::character varying, 'Trusts'::character varying, 'Subnets'::character varying, 'Infrastructure'::character varying, 'Users'::character varying, 'Groups'::character varying]::text[])", name: "chk_directory_runs_type"
    t.check_constraint "forests_discovered >= 0 AND domains_discovered >= 0 AND domain_controllers_discovered >= 0 AND sites_discovered >= 0 AND trusts_discovered >= 0 AND subnets_discovered >= 0 AND users_discovered >= 0 AND objects_created >= 0 AND objects_updated >= 0 AND objects_unchanged >= 0 AND objects_failed >= 0 AND warning_count >= 0 AND error_count >= 0 AND groups_discovered >= 0 AND direct_memberships_discovered >= 0 AND primary_memberships_discovered >= 0 AND memberships_created >= 0 AND memberships_updated >= 0 AND memberships_unchanged >= 0", name: "chk_directory_runs_counters"
    t.check_constraint "status::text = 'Pending'::text AND started_at IS NULL AND completed_at IS NULL OR status::text = 'Running'::text AND started_at IS NOT NULL AND completed_at IS NULL OR (status::text = ANY (ARRAY['Successful'::character varying, 'Partial'::character varying, 'Failed'::character varying]::text[])) AND started_at IS NOT NULL AND completed_at IS NOT NULL OR status::text = 'Cancelled'::text AND completed_at IS NOT NULL", name: "chk_directory_runs_lifecycle"
    t.check_constraint "status::text = ANY (ARRAY['Pending'::character varying, 'Running'::character varying, 'Successful'::character varying, 'Partial'::character varying, 'Failed'::character varying, 'Cancelled'::character varying]::text[])", name: "chk_directory_runs_status"
    t.check_constraint "trigger_type::text = ANY (ARRAY['Manual'::character varying, 'Scheduled'::character varying, 'System'::character varying]::text[])", name: "chk_directory_runs_trigger"
  end

  create_table "directory_domain_controllers", force: :cascade do |t|
    t.bigint "directory_domain_id", null: false
    t.bigint "directory_site_id"
    t.bigint "infrastructure_asset_id"
    t.string "hostname", limit: 255, null: false
    t.string "fqdn", limit: 253, null: false
    t.string "ipv4_address", limit: 45
    t.string "ipv6_address", limit: 45
    t.string "operating_system"
    t.string "operating_system_version"
    t.text "distinguished_name"
    t.string "ad_object_guid", limit: 36
    t.boolean "global_catalog"
    t.boolean "read_only"
    t.boolean "pdc_emulator"
    t.boolean "rid_master"
    t.boolean "infrastructure_master"
    t.boolean "schema_master"
    t.boolean "domain_naming_master"
    t.integer "ldap_port", default: 389, null: false
    t.integer "ldaps_port", default: 636, null: false
    t.integer "global_catalog_port", default: 3268, null: false
    t.integer "global_catalog_ssl_port", default: 3269, null: false
    t.string "status", default: "Active", null: false
    t.string "discovery_status", default: "Pending", null: false
    t.datetime "last_discovered_at"
    t.datetime "last_successful_discovery_at"
    t.text "last_discovery_error"
    t.text "description"
    t.text "notes"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index "lower((fqdn)::text)", name: "idx_directory_dc_fqdn", unique: true
    t.index ["ad_object_guid"], name: "idx_directory_dc_guid", unique: true
    t.index ["directory_domain_id"], name: "index_directory_domain_controllers_on_directory_domain_id"
    t.index ["directory_site_id"], name: "index_directory_domain_controllers_on_directory_site_id"
    t.index ["discovery_status"], name: "index_directory_domain_controllers_on_discovery_status"
    t.index ["global_catalog"], name: "index_directory_domain_controllers_on_global_catalog"
    t.index ["hostname"], name: "index_directory_domain_controllers_on_hostname"
    t.index ["infrastructure_asset_id"], name: "index_directory_domain_controllers_on_infrastructure_asset_id", unique: true
    t.index ["read_only"], name: "index_directory_domain_controllers_on_read_only"
    t.index ["status"], name: "index_directory_domain_controllers_on_status"
    t.check_constraint "discovery_status::text = ANY (ARRAY['Pending'::character varying, 'Running'::character varying, 'Successful'::character varying, 'Partial'::character varying, 'Failed'::character varying]::text[])", name: "chk_directory_dc_discovery"
    t.check_constraint "ldap_port >= 1 AND ldap_port <= 65535 AND ldaps_port >= 1 AND ldaps_port <= 65535 AND global_catalog_port >= 1 AND global_catalog_port <= 65535 AND global_catalog_ssl_port >= 1 AND global_catalog_ssl_port <= 65535", name: "chk_directory_dc_ports"
    t.check_constraint "status::text = ANY (ARRAY['Active'::character varying, 'Maintenance'::character varying, 'Inactive'::character varying, 'Retired'::character varying]::text[])", name: "chk_directory_dc_status"
  end

  create_table "directory_domains", force: :cascade do |t|
    t.bigint "directory_forest_id", null: false
    t.bigint "parent_domain_id"
    t.string "dns_name", limit: 253, null: false
    t.string "netbios_name", limit: 15
    t.string "display_name", limit: 255
    t.text "distinguished_name"
    t.string "ad_object_guid", limit: 36
    t.string "domain_sid"
    t.string "domain_type", default: "Child", null: false
    t.string "functional_level"
    t.string "pdc_emulator"
    t.string "rid_master"
    t.string "infrastructure_master"
    t.string "status", default: "Active", null: false
    t.string "discovery_status", default: "Pending", null: false
    t.boolean "discovery_enabled", default: false, null: false
    t.datetime "last_discovered_at"
    t.datetime "last_successful_discovery_at"
    t.text "last_discovery_error"
    t.text "description"
    t.text "notes"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index "lower((dns_name)::text)", name: "idx_directory_domains_dns", unique: true
    t.index ["ad_object_guid"], name: "index_directory_domains_on_ad_object_guid", unique: true
    t.index ["directory_forest_id"], name: "idx_directory_domains_one_root", unique: true, where: "((domain_type)::text = 'Root'::text)"
    t.index ["directory_forest_id"], name: "index_directory_domains_on_directory_forest_id"
    t.index ["discovery_status"], name: "index_directory_domains_on_discovery_status"
    t.index ["domain_sid"], name: "index_directory_domains_on_domain_sid", unique: true
    t.index ["domain_type"], name: "index_directory_domains_on_domain_type"
    t.index ["netbios_name"], name: "index_directory_domains_on_netbios_name"
    t.index ["parent_domain_id"], name: "index_directory_domains_on_parent_domain_id"
    t.index ["status"], name: "index_directory_domains_on_status"
    t.check_constraint "(domain_type::text = ANY (ARRAY['Root'::character varying, 'Tree Root'::character varying]::text[])) AND parent_domain_id IS NULL OR domain_type::text = 'Child'::text AND parent_domain_id IS NOT NULL", name: "chk_directory_domains_parent"
    t.check_constraint "discovery_status::text = ANY (ARRAY['Pending'::character varying, 'Running'::character varying, 'Successful'::character varying, 'Partial'::character varying, 'Failed'::character varying]::text[])", name: "chk_directory_domains_discovery"
    t.check_constraint "domain_type::text = ANY (ARRAY['Root'::character varying, 'Child'::character varying, 'Tree Root'::character varying]::text[])", name: "chk_directory_domains_type"
    t.check_constraint "parent_domain_id IS NULL OR parent_domain_id <> id", name: "chk_directory_domains_self_parent"
    t.check_constraint "status::text = ANY (ARRAY['Active'::character varying, 'Inactive'::character varying, 'Retired'::character varying, 'Unconfirmed'::character varying]::text[])", name: "chk_directory_domains_status"
  end

  create_table "directory_forests", force: :cascade do |t|
    t.string "name", limit: 253, null: false
    t.string "root_domain", limit: 253, null: false
    t.string "display_name", limit: 255
    t.string "functional_level"
    t.string "ad_object_guid", limit: 36
    t.string "status", default: "Active", null: false
    t.string "discovery_status", default: "Pending", null: false
    t.boolean "discovery_enabled", default: false, null: false
    t.datetime "last_discovered_at"
    t.datetime "last_successful_discovery_at"
    t.text "last_discovery_error"
    t.text "description"
    t.text "notes"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index "lower((name)::text)", name: "idx_directory_forests_name", unique: true
    t.index "lower((root_domain)::text)", name: "idx_directory_forests_root", unique: true
    t.index ["ad_object_guid"], name: "index_directory_forests_on_ad_object_guid", unique: true
    t.index ["discovery_status"], name: "index_directory_forests_on_discovery_status"
    t.index ["status"], name: "index_directory_forests_on_status"
    t.check_constraint "discovery_status::text = ANY (ARRAY['Pending'::character varying, 'Running'::character varying, 'Successful'::character varying, 'Partial'::character varying, 'Failed'::character varying]::text[])", name: "chk_directory_forests_discovery"
    t.check_constraint "status::text = ANY (ARRAY['Active'::character varying, 'Inactive'::character varying, 'Retired'::character varying]::text[])", name: "chk_directory_forests_status"
  end

  create_table "directory_group_memberships", force: :cascade do |t|
    t.bigint "directory_group_id", null: false
    t.bigint "member_directory_user_id"
    t.bigint "member_directory_group_id"
    t.bigint "member_directory_domain_id"
    t.text "member_distinguished_name", null: false
    t.uuid "member_object_guid"
    t.string "member_object_sid", limit: 255
    t.string "identity_key", limit: 64, null: false
    t.string "membership_type", limit: 32, default: "Direct", null: false
    t.string "member_type", limit: 32, default: "Unknown", null: false
    t.string "resolution_status", limit: 32, default: "Unresolved", null: false
    t.string "status", limit: 32, default: "Active", null: false
    t.datetime "first_discovered_at", null: false
    t.datetime "last_discovered_at", null: false
    t.text "resolution_details"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.bigint "directory_discovery_run_id"
    t.index ["directory_discovery_run_id"], name: "idx_dgm_discovery_run"
    t.index ["directory_group_id", "membership_type", "identity_key"], name: "idx_dgm_unique_relationship", unique: true
    t.index ["last_discovered_at"], name: "idx_dgm_last_discovered"
    t.index ["member_directory_domain_id"], name: "idx_dgm_domain"
    t.index ["member_directory_group_id"], name: "idx_dgm_nested_group"
    t.index ["member_directory_user_id"], name: "idx_dgm_user"
    t.index ["member_object_guid"], name: "idx_dgm_guid"
    t.index ["member_object_sid"], name: "idx_dgm_sid"
    t.index ["member_type"], name: "idx_dgm_member_type"
    t.index ["membership_type"], name: "idx_dgm_relationship_type"
    t.index ["resolution_status"], name: "idx_dgm_resolution"
    t.index ["status"], name: "idx_dgm_status"
    t.check_constraint "NOT (member_directory_user_id IS NOT NULL AND member_directory_group_id IS NOT NULL)", name: "chk_dgm_exclusive_member"
    t.check_constraint "identity_key::text ~ '^[0-9a-f]{64}$'::text", name: "chk_dgm_identity_key"
    t.check_constraint "last_discovered_at >= first_discovered_at", name: "chk_dgm_observation_order"
    t.check_constraint "length(btrim(member_distinguished_name)) > 0", name: "chk_dgm_dn_present"
    t.check_constraint "member_type::text = ANY (ARRAY['User'::character varying, 'Group'::character varying, 'Computer'::character varying, 'Foreign Security Principal'::character varying, 'Other'::character varying, 'Unknown'::character varying]::text[])", name: "chk_dgm_member_type"
    t.check_constraint "membership_type::text = ANY (ARRAY['Direct'::character varying, 'Primary'::character varying]::text[])", name: "chk_dgm_membership_type"
    t.check_constraint "resolution_status::text = 'Resolved'::text AND member_directory_domain_id IS NOT NULL AND (member_type::text = 'User'::text AND member_directory_user_id IS NOT NULL AND member_directory_group_id IS NULL OR member_type::text = 'Group'::text AND member_directory_group_id IS NOT NULL AND member_directory_user_id IS NULL) OR (resolution_status::text = ANY (ARRAY['Unresolved'::character varying, 'Ambiguous'::character varying]::text[])) AND member_directory_user_id IS NULL AND member_directory_group_id IS NULL", name: "chk_dgm_resolution_consistency"
    t.check_constraint "resolution_status::text = ANY (ARRAY['Resolved'::character varying, 'Unresolved'::character varying, 'Ambiguous'::character varying]::text[])", name: "chk_dgm_resolution"
    t.check_constraint "status::text = ANY (ARRAY['Active'::character varying, 'Missing'::character varying]::text[])", name: "chk_dgm_status"
  end

  create_table "directory_groups", force: :cascade do |t|
    t.bigint "directory_domain_id", null: false
    t.bigint "directory_discovery_run_id"
    t.uuid "ad_object_guid", null: false
    t.string "object_sid", limit: 255
    t.string "sam_account_name", limit: 256, null: false
    t.string "common_name", limit: 255
    t.string "display_name", limit: 255
    t.text "distinguished_name", null: false
    t.bigint "group_type"
    t.string "group_scope", limit: 32, default: "Unknown", null: false
    t.string "group_category", limit: 32, default: "Unknown", null: false
    t.boolean "security_enabled"
    t.boolean "built_in"
    t.integer "admin_count"
    t.boolean "is_critical_system_object"
    t.text "description"
    t.text "managed_by_distinguished_name"
    t.string "email", limit: 1024
    t.text "notes"
    t.bigint "direct_member_count"
    t.string "membership_discovery_status", limit: 32, default: "Pending", null: false
    t.datetime "last_membership_discovery_at"
    t.datetime "ad_created_at"
    t.datetime "ad_changed_at"
    t.string "status", limit: 32, default: "Active", null: false
    t.string "discovery_status", limit: 32, default: "Pending", null: false
    t.datetime "first_discovered_at"
    t.datetime "last_discovered_at"
    t.datetime "last_successful_discovery_at"
    t.text "last_discovery_error"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["built_in"], name: "idx_directory_groups_builtin"
    t.index ["directory_discovery_run_id"], name: "idx_directory_groups_discovery_run"
    t.index ["directory_domain_id", "ad_object_guid"], name: "idx_directory_groups_domain_guid", unique: true
    t.index ["directory_domain_id", "sam_account_name"], name: "idx_directory_groups_domain_sam"
    t.index ["directory_domain_id", "status"], name: "idx_directory_groups_domain_status"
    t.index ["discovery_status"], name: "idx_directory_groups_discovery_status"
    t.index ["display_name"], name: "idx_directory_groups_display_name"
    t.index ["group_category"], name: "idx_directory_groups_category"
    t.index ["group_scope"], name: "idx_directory_groups_scope"
    t.index ["last_discovered_at"], name: "idx_directory_groups_last_discovered"
    t.index ["last_membership_discovery_at"], name: "idx_directory_groups_last_membership"
    t.index ["membership_discovery_status"], name: "idx_directory_groups_membership_status"
    t.index ["object_sid"], name: "idx_directory_groups_sid"
    t.index ["security_enabled"], name: "idx_directory_groups_security"
    t.check_constraint "admin_count IS NULL OR admin_count >= 0", name: "chk_directory_groups_admin_count"
    t.check_constraint "direct_member_count IS NULL OR direct_member_count >= 0", name: "chk_directory_groups_member_count"
    t.check_constraint "discovery_status::text = ANY (ARRAY['Pending'::character varying, 'Successful'::character varying, 'Failed'::character varying]::text[])", name: "chk_directory_groups_discovery_status"
    t.check_constraint "first_discovered_at IS NULL OR last_discovered_at IS NULL OR last_discovered_at >= first_discovered_at", name: "chk_directory_groups_observation_order"
    t.check_constraint "group_category::text = ANY (ARRAY['Security'::character varying, 'Distribution'::character varying, 'Unknown'::character varying]::text[])", name: "chk_directory_groups_category"
    t.check_constraint "group_scope::text = ANY (ARRAY['Global'::character varying, 'Universal'::character varying, 'Domain Local'::character varying, 'Builtin Local'::character varying, 'Unknown'::character varying]::text[])", name: "chk_directory_groups_scope"
    t.check_constraint "last_successful_discovery_at IS NULL OR last_discovered_at IS NULL OR last_successful_discovery_at <= last_discovered_at", name: "chk_directory_groups_success_order"
    t.check_constraint "length(btrim(distinguished_name)) > 0", name: "chk_directory_groups_dn_present"
    t.check_constraint "length(btrim(sam_account_name::text)) > 0", name: "chk_directory_groups_sam_present"
    t.check_constraint "membership_discovery_status::text = ANY (ARRAY['Pending'::character varying, 'Successful'::character varying, 'Partial'::character varying, 'Failed'::character varying]::text[])", name: "chk_directory_groups_membership_status"
    t.check_constraint "status::text = ANY (ARRAY['Active'::character varying, 'Missing'::character varying, 'Retired'::character varying]::text[])", name: "chk_directory_groups_status"
  end

  create_table "directory_sites", force: :cascade do |t|
    t.bigint "directory_forest_id", null: false
    t.string "name", limit: 255, null: false
    t.string "display_name", limit: 255
    t.text "distinguished_name"
    t.string "ad_object_guid", limit: 36
    t.string "location"
    t.string "status", default: "Active", null: false
    t.string "discovery_status", default: "Pending", null: false
    t.datetime "last_discovered_at"
    t.datetime "last_successful_discovery_at"
    t.text "last_discovery_error"
    t.text "description"
    t.text "notes"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index "directory_forest_id, lower((name)::text)", name: "idx_directory_sites_forest_name", unique: true
    t.index ["ad_object_guid"], name: "index_directory_sites_on_ad_object_guid", unique: true
    t.index ["directory_forest_id"], name: "index_directory_sites_on_directory_forest_id"
    t.index ["discovery_status"], name: "index_directory_sites_on_discovery_status"
    t.index ["status"], name: "index_directory_sites_on_status"
    t.check_constraint "discovery_status::text = ANY (ARRAY['Pending'::character varying, 'Running'::character varying, 'Successful'::character varying, 'Partial'::character varying, 'Failed'::character varying]::text[])", name: "chk_directory_sites_discovery"
    t.check_constraint "status::text = ANY (ARRAY['Active'::character varying, 'Inactive'::character varying, 'Retired'::character varying]::text[])", name: "chk_directory_sites_status"
  end

  create_table "directory_subnets", force: :cascade do |t|
    t.bigint "directory_forest_id", null: false
    t.bigint "directory_site_id"
    t.cidr "network", null: false
    t.string "display_name", limit: 255
    t.string "location"
    t.text "distinguished_name"
    t.string "ad_object_guid", limit: 36
    t.string "status", default: "Active", null: false
    t.string "discovery_status", default: "Pending", null: false
    t.datetime "last_discovered_at"
    t.datetime "last_successful_discovery_at"
    t.text "last_discovery_error"
    t.text "description"
    t.text "notes"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["ad_object_guid"], name: "index_directory_subnets_on_ad_object_guid", unique: true
    t.index ["directory_forest_id", "network"], name: "idx_directory_subnets_forest_network", unique: true
    t.index ["directory_forest_id"], name: "index_directory_subnets_on_directory_forest_id"
    t.index ["directory_site_id"], name: "index_directory_subnets_on_directory_site_id"
    t.index ["discovery_status"], name: "index_directory_subnets_on_discovery_status"
    t.index ["status"], name: "index_directory_subnets_on_status"
    t.check_constraint "discovery_status::text = ANY (ARRAY['Pending'::character varying, 'Running'::character varying, 'Successful'::character varying, 'Partial'::character varying, 'Failed'::character varying]::text[])", name: "chk_directory_subnets_discovery"
    t.check_constraint "status::text = ANY (ARRAY['Active'::character varying, 'Inactive'::character varying, 'Retired'::character varying]::text[])", name: "chk_directory_subnets_status"
  end

  create_table "directory_trusts", force: :cascade do |t|
    t.bigint "source_domain_id", null: false
    t.bigint "target_domain_id"
    t.string "target_dns_name", limit: 253, null: false
    t.string "target_netbios_name", limit: 15
    t.string "direction", default: "Unknown", null: false
    t.string "trust_type", default: "Unknown", null: false
    t.string "trust_scope", default: "Unknown", null: false
    t.boolean "intra_forest"
    t.boolean "transitive"
    t.boolean "forest_transitive"
    t.boolean "selective_authentication"
    t.boolean "sid_filtering_enabled"
    t.bigint "trust_attributes"
    t.text "distinguished_name"
    t.string "ad_object_guid", limit: 36
    t.string "status", default: "Unconfirmed", null: false
    t.string "discovery_status", default: "Pending", null: false
    t.datetime "last_discovered_at"
    t.datetime "last_successful_discovery_at"
    t.text "last_discovery_error"
    t.text "description"
    t.text "notes"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index "source_domain_id, lower((target_dns_name)::text)", name: "idx_directory_trusts_source_target", unique: true
    t.index ["ad_object_guid"], name: "index_directory_trusts_on_ad_object_guid", unique: true
    t.index ["direction"], name: "index_directory_trusts_on_direction"
    t.index ["discovery_status"], name: "index_directory_trusts_on_discovery_status"
    t.index ["intra_forest"], name: "index_directory_trusts_on_intra_forest"
    t.index ["source_domain_id"], name: "index_directory_trusts_on_source_domain_id"
    t.index ["status"], name: "index_directory_trusts_on_status"
    t.index ["target_domain_id"], name: "index_directory_trusts_on_target_domain_id"
    t.index ["trust_scope"], name: "index_directory_trusts_on_trust_scope"
    t.index ["trust_type"], name: "index_directory_trusts_on_trust_type"
    t.check_constraint "direction::text = ANY (ARRAY['Inbound'::character varying, 'Outbound'::character varying, 'Bidirectional'::character varying, 'Disabled'::character varying, 'Unknown'::character varying]::text[])", name: "chk_directory_trusts_direction"
    t.check_constraint "discovery_status::text = ANY (ARRAY['Pending'::character varying, 'Running'::character varying, 'Successful'::character varying, 'Partial'::character varying, 'Failed'::character varying]::text[])", name: "chk_directory_trusts_discovery"
    t.check_constraint "status::text = ANY (ARRAY['Active'::character varying, 'Inactive'::character varying, 'Unconfirmed'::character varying, 'Retired'::character varying]::text[])", name: "chk_directory_trusts_status"
    t.check_constraint "target_domain_id IS NULL OR source_domain_id <> target_domain_id", name: "chk_directory_trusts_self_target"
    t.check_constraint "trust_attributes IS NULL OR trust_attributes >= 0 AND trust_attributes <= '4294967295'::bigint", name: "chk_directory_trusts_attributes"
    t.check_constraint "trust_scope::text = ANY (ARRAY['Intra-Forest'::character varying, 'Forest'::character varying, 'External'::character varying, 'Realm'::character varying, 'Unknown'::character varying]::text[])", name: "chk_directory_trusts_scope"
    t.check_constraint "trust_type::text = ANY (ARRAY['Uplevel'::character varying, 'Downlevel'::character varying, 'MIT'::character varying, 'DCE'::character varying, 'Unknown'::character varying]::text[])", name: "chk_directory_trusts_type"
  end

  create_table "directory_users", force: :cascade do |t|
    t.bigint "directory_domain_id", null: false
    t.bigint "directory_discovery_run_id"
    t.uuid "ad_object_guid", null: false
    t.string "object_sid", limit: 255
    t.string "sam_account_name", limit: 256, null: false
    t.string "user_principal_name", limit: 1024
    t.text "distinguished_name", null: false
    t.string "given_name", limit: 255
    t.string "surname", limit: 255
    t.string "display_name", limit: 255
    t.string "initials", limit: 64
    t.string "department", limit: 255
    t.string "company", limit: 255
    t.string "job_title", limit: 255
    t.text "manager_distinguished_name"
    t.string "employee_id", limit: 255
    t.string "employee_number", limit: 255
    t.string "email", limit: 1024
    t.string "telephone_number", limit: 255
    t.string "mobile_number", limit: 255
    t.string "office", limit: 255
    t.bigint "user_account_control"
    t.bigint "computed_user_account_control"
    t.boolean "account_enabled"
    t.boolean "account_locked"
    t.boolean "account_expired"
    t.boolean "password_expired"
    t.boolean "password_never_expires"
    t.boolean "password_change_required"
    t.boolean "password_not_required"
    t.boolean "smartcard_required"
    t.datetime "account_expires_at"
    t.datetime "password_last_set_at"
    t.datetime "password_expires_at"
    t.datetime "last_logon_timestamp"
    t.datetime "lockout_at"
    t.datetime "ad_created_at"
    t.datetime "ad_changed_at"
    t.string "status", limit: 32, default: "Active", null: false
    t.string "discovery_status", limit: 32, default: "Pending", null: false
    t.datetime "first_discovered_at"
    t.datetime "last_discovered_at"
    t.datetime "last_successful_discovery_at"
    t.text "last_discovery_error"
    t.text "description"
    t.text "notes"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["account_enabled"], name: "index_directory_users_on_account_enabled"
    t.index ["account_locked"], name: "index_directory_users_on_account_locked"
    t.index ["department"], name: "index_directory_users_on_department"
    t.index ["directory_discovery_run_id"], name: "index_directory_users_on_directory_discovery_run_id"
    t.index ["directory_domain_id", "ad_object_guid"], name: "idx_directory_users_domain_guid", unique: true
    t.index ["directory_domain_id", "sam_account_name"], name: "idx_directory_users_domain_sam"
    t.index ["directory_domain_id", "status"], name: "idx_directory_users_domain_status"
    t.index ["directory_domain_id"], name: "index_directory_users_on_directory_domain_id"
    t.index ["discovery_status"], name: "index_directory_users_on_discovery_status"
    t.index ["display_name"], name: "index_directory_users_on_display_name"
    t.index ["email"], name: "index_directory_users_on_email"
    t.index ["last_discovered_at"], name: "index_directory_users_on_last_discovered_at"
    t.index ["object_sid"], name: "index_directory_users_on_object_sid"
    t.index ["user_principal_name"], name: "index_directory_users_on_user_principal_name"
    t.check_constraint "btrim(distinguished_name) <> ''::text", name: "chk_directory_users_dn_present"
    t.check_constraint "btrim(sam_account_name::text) <> ''::text", name: "chk_directory_users_sam_present"
    t.check_constraint "computed_user_account_control >= 0", name: "chk_directory_users_computed_uac"
    t.check_constraint "discovery_status::text = ANY (ARRAY['Pending'::character varying, 'Running'::character varying, 'Successful'::character varying, 'Partial'::character varying, 'Failed'::character varying]::text[])", name: "chk_directory_users_discovery_status"
    t.check_constraint "status::text = ANY (ARRAY['Active'::character varying, 'Missing'::character varying, 'Retired'::character varying]::text[])", name: "chk_directory_users_status"
    t.check_constraint "user_account_control >= 0", name: "chk_directory_users_uac"
  end

  create_table "enterprise_alert_rules", force: :cascade do |t|
    t.bigint "enterprise_monitoring_target_id", null: false
    t.bigint "registered_by_id", null: false
    t.bigint "approved_by_id"
    t.string "name", null: false
    t.string "platform", null: false
    t.string "metric_name", null: false
    t.string "dimension", default: "", null: false
    t.string "operator", null: false
    t.decimal "threshold", precision: 24, scale: 6, null: false
    t.integer "consecutive_breaches", default: 3, null: false
    t.integer "consecutive_recoveries", default: 2, null: false
    t.integer "maximum_age_seconds", default: 900, null: false
    t.string "severity", null: false
    t.boolean "active", default: false, null: false
    t.datetime "approved_at"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["approved_by_id"], name: "index_enterprise_alert_rules_on_approved_by_id"
    t.index ["enterprise_monitoring_target_id"], name: "idx_ear_target"
    t.index ["registered_by_id"], name: "index_enterprise_alert_rules_on_registered_by_id"
    t.check_constraint "NOT active OR approved_by_id IS NOT NULL AND approved_at IS NOT NULL AND approved_by_id <> registered_by_id", name: "chk_ear_independent_approval"
  end

  create_table "enterprise_collection_executions", force: :cascade do |t|
    t.bigint "enterprise_monitoring_collector_id", null: false
    t.bigint "enterprise_monitoring_target_id", null: false
    t.bigint "submitted_by_id", null: false
    t.string "execution_id", null: false
    t.string "source_sha256", null: false
    t.integer "sample_count", default: 0, null: false
    t.integer "event_count", default: 0, null: false
    t.datetime "observed_at", null: false
    t.datetime "received_at", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["enterprise_monitoring_collector_id", "execution_id"], name: "idx_ece_execution", unique: true
    t.index ["enterprise_monitoring_collector_id"], name: "idx_ece_collector"
    t.index ["enterprise_monitoring_target_id"], name: "idx_ece_target"
    t.index ["submitted_by_id"], name: "index_enterprise_collection_executions_on_submitted_by_id"
  end

  create_table "enterprise_collector_targets", force: :cascade do |t|
    t.bigint "enterprise_monitoring_collector_id", null: false
    t.bigint "enterprise_monitoring_target_id", null: false
    t.bigint "authorised_by_id", null: false
    t.boolean "active", default: true, null: false
    t.text "rationale", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["authorised_by_id"], name: "index_enterprise_collector_targets_on_authorised_by_id"
    t.index ["enterprise_monitoring_collector_id", "enterprise_monitoring_target_id"], name: "idx_ect_identity", unique: true
    t.index ["enterprise_monitoring_collector_id"], name: "idx_ect_collector"
    t.index ["enterprise_monitoring_target_id"], name: "idx_ect_target"
  end

  create_table "enterprise_escalation_events", force: :cascade do |t|
    t.bigint "enterprise_escalation_policy_id", null: false
    t.bigint "enterprise_escalation_record_id"
    t.bigint "actor_id", null: false
    t.string "action", null: false
    t.text "rationale", null: false
    t.jsonb "details", default: {}, null: false
    t.datetime "occurred_at", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["actor_id"], name: "index_enterprise_escalation_events_on_actor_id"
    t.index ["enterprise_escalation_policy_id"], name: "idx_eee_policy"
    t.index ["enterprise_escalation_record_id"], name: "idx_eee_record"
  end

  create_table "enterprise_escalation_policies", force: :cascade do |t|
    t.string "code", null: false
    t.string "name", null: false
    t.text "description", null: false
    t.string "minimum_severity", null: false
    t.integer "minimum_alert_count", default: 1, null: false
    t.boolean "active", default: false, null: false
    t.bigint "registered_by_id", null: false
    t.bigint "approved_by_id"
    t.datetime "approved_at"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["approved_by_id"], name: "index_enterprise_escalation_policies_on_approved_by_id"
    t.index ["code"], name: "index_enterprise_escalation_policies_on_code", unique: true
    t.index ["registered_by_id"], name: "index_enterprise_escalation_policies_on_registered_by_id"
    t.check_constraint "NOT active OR approved_by_id IS NOT NULL AND approved_at IS NOT NULL AND approved_by_id <> registered_by_id", name: "chk_eep_independent_approval"
    t.check_constraint "minimum_alert_count >= 1 AND minimum_alert_count <= 1000", name: "chk_eep_alert_count"
    t.check_constraint "minimum_severity::text = ANY (ARRAY['Medium'::character varying, 'High'::character varying, 'Critical'::character varying]::text[])", name: "chk_eep_severity"
  end

  create_table "enterprise_escalation_records", force: :cascade do |t|
    t.bigint "enterprise_escalation_policy_id", null: false
    t.bigint "enterprise_monitoring_alert_id", null: false
    t.bigint "cmdb_configuration_item_id", null: false
    t.bigint "itsm_ticket_id"
    t.string "status", default: "PendingReview", null: false
    t.text "rationale", null: false
    t.datetime "evaluated_at", null: false
    t.datetime "linked_at"
    t.bigint "registered_by_id", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["cmdb_configuration_item_id"], name: "idx_eer_ci"
    t.index ["enterprise_escalation_policy_id", "enterprise_monitoring_alert_id"], name: "idx_eer_unique_escalation", unique: true
    t.index ["enterprise_escalation_policy_id"], name: "idx_eer_policy"
    t.index ["enterprise_monitoring_alert_id"], name: "idx_eer_alert"
    t.index ["itsm_ticket_id"], name: "index_enterprise_escalation_records_on_itsm_ticket_id"
    t.index ["registered_by_id"], name: "index_enterprise_escalation_records_on_registered_by_id"
    t.check_constraint "status::text <> 'Linked'::text OR itsm_ticket_id IS NOT NULL AND linked_at IS NOT NULL", name: "chk_eer_linked_ticket"
    t.check_constraint "status::text = ANY (ARRAY['PendingReview'::character varying, 'Linked'::character varying, 'Withdrawn'::character varying]::text[])", name: "chk_eer_status"
  end

  create_table "enterprise_governance_closures", force: :cascade do |t|
    t.bigint "enterprise_implementation_review_id", null: false
    t.bigint "change_request_id"
    t.bigint "enterprise_release_id"
    t.bigint "closed_by_id", null: false
    t.string "operational_outcome", null: false
    t.text "rationale", null: false
    t.datetime "closed_at", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["change_request_id"], name: "idx_unique_change_closure", unique: true, where: "(change_request_id IS NOT NULL)"
    t.index ["change_request_id"], name: "index_enterprise_governance_closures_on_change_request_id"
    t.index ["closed_by_id"], name: "index_enterprise_governance_closures_on_closed_by_id"
    t.index ["enterprise_implementation_review_id"], name: "idx_on_enterprise_implementation_review_id_898199ebef", unique: true
    t.index ["enterprise_release_id"], name: "idx_unique_release_closure", unique: true, where: "(enterprise_release_id IS NOT NULL)"
    t.index ["enterprise_release_id"], name: "index_enterprise_governance_closures_on_enterprise_release_id"
    t.check_constraint "((change_request_id IS NOT NULL)::integer + (enterprise_release_id IS NOT NULL)::integer) = 1", name: "chk_closure_single_subject"
    t.check_constraint "operational_outcome::text = ANY (ARRAY['Implemented'::character varying, 'Deployed'::character varying, 'RolledBack'::character varying]::text[])", name: "chk_closure_outcome"
  end

  create_table "enterprise_implementation_reviews", force: :cascade do |t|
    t.bigint "change_request_id"
    t.bigint "enterprise_release_id"
    t.bigint "reviewed_by_id", null: false
    t.string "operational_outcome", null: false
    t.string "objective_result", null: false
    t.string "service_impact", null: false
    t.text "summary", null: false
    t.text "verification_evidence", null: false
    t.text "lessons_learned", null: false
    t.text "corrective_actions", null: false
    t.text "recovery_disposition", null: false
    t.jsonb "context_snapshot", default: {}, null: false
    t.datetime "reviewed_at", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["change_request_id", "reviewed_at"], name: "idx_pir_change_history"
    t.index ["change_request_id"], name: "index_enterprise_implementation_reviews_on_change_request_id"
    t.index ["enterprise_release_id", "reviewed_at"], name: "idx_pir_release_history"
    t.index ["enterprise_release_id"], name: "idx_on_enterprise_release_id_2679e963bf"
    t.index ["reviewed_by_id"], name: "index_enterprise_implementation_reviews_on_reviewed_by_id"
    t.check_constraint "((change_request_id IS NOT NULL)::integer + (enterprise_release_id IS NOT NULL)::integer) = 1", name: "chk_pir_single_subject"
    t.check_constraint "objective_result::text = ANY (ARRAY['Met'::character varying, 'PartiallyMet'::character varying, 'NotMet'::character varying]::text[])", name: "chk_pir_objective"
    t.check_constraint "operational_outcome::text = ANY (ARRAY['Implemented'::character varying, 'Deployed'::character varying, 'Failed'::character varying, 'RolledBack'::character varying]::text[])", name: "chk_pir_outcome"
    t.check_constraint "service_impact::text = ANY (ARRAY['None'::character varying, 'Minor'::character varying, 'Major'::character varying, 'Critical'::character varying, 'Unknown'::character varying]::text[])", name: "chk_pir_service_impact"
  end

  create_table "enterprise_monitoring_alerts", force: :cascade do |t|
    t.bigint "enterprise_alert_rule_id", null: false
    t.bigint "acknowledged_by_id"
    t.string "status", default: "Active", null: false
    t.string "severity", null: false
    t.decimal "last_value", precision: 24, scale: 6, null: false
    t.datetime "first_detected_at", null: false
    t.datetime "last_observed_at", null: false
    t.datetime "acknowledged_at"
    t.datetime "resolved_at"
    t.text "acknowledgement"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["acknowledged_by_id"], name: "index_enterprise_monitoring_alerts_on_acknowledged_by_id"
    t.index ["enterprise_alert_rule_id"], name: "idx_ema_one_open", unique: true, where: "((status)::text = ANY ((ARRAY['Active'::character varying, 'Acknowledged'::character varying])::text[]))"
    t.index ["enterprise_alert_rule_id"], name: "idx_ema_rule"
    t.check_constraint "status::text = ANY (ARRAY['Active'::character varying, 'Acknowledged'::character varying, 'Resolved'::character varying]::text[])", name: "chk_ema_status"
  end

  create_table "enterprise_monitoring_collectors", force: :cascade do |t|
    t.string "code", null: false
    t.string "name", null: false
    t.string "platform", null: false
    t.string "secret_env_key", null: false
    t.boolean "active", default: false, null: false
    t.bigint "registered_by_id", null: false
    t.bigint "approved_by_id"
    t.datetime "approved_at"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["approved_by_id"], name: "index_enterprise_monitoring_collectors_on_approved_by_id"
    t.index ["code"], name: "index_enterprise_monitoring_collectors_on_code", unique: true
    t.index ["registered_by_id"], name: "index_enterprise_monitoring_collectors_on_registered_by_id"
    t.check_constraint "NOT active OR approved_by_id IS NOT NULL AND approved_at IS NOT NULL AND approved_by_id <> registered_by_id", name: "chk_emc_independent_approval"
  end

  create_table "enterprise_monitoring_events", force: :cascade do |t|
    t.bigint "enterprise_monitoring_profile_id", null: false
    t.bigint "enterprise_monitoring_target_id"
    t.bigint "actor_id", null: false
    t.string "action", null: false
    t.text "rationale", null: false
    t.jsonb "details", default: {}, null: false
    t.datetime "occurred_at", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["actor_id"], name: "index_enterprise_monitoring_events_on_actor_id"
    t.index ["enterprise_monitoring_profile_id"], name: "idx_em_events_profile"
    t.index ["enterprise_monitoring_target_id"], name: "idx_em_events_target"
  end

  create_table "enterprise_monitoring_observations", force: :cascade do |t|
    t.bigint "enterprise_monitoring_target_id", null: false
    t.string "source_system", null: false
    t.bigint "source_record_id", null: false
    t.string "health_status", null: false
    t.datetime "observed_at", null: false
    t.jsonb "evidence", default: {}, null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["enterprise_monitoring_target_id", "observed_at", "id"], name: "idx_em_observation_chronology"
    t.index ["enterprise_monitoring_target_id", "source_system", "source_record_id"], name: "idx_em_observation_identity", unique: true
    t.index ["enterprise_monitoring_target_id"], name: "idx_em_observations_target"
    t.check_constraint "health_status::text = ANY (ARRAY['Healthy'::character varying, 'Degraded'::character varying, 'Unavailable'::character varying, 'Unknown'::character varying]::text[])", name: "chk_em_observation_health"
  end

  create_table "enterprise_monitoring_profiles", force: :cascade do |t|
    t.string "code", null: false
    t.string "name", null: false
    t.string "monitoring_type", null: false
    t.text "description", null: false
    t.integer "maximum_age_seconds", default: 900, null: false
    t.boolean "active", default: false, null: false
    t.bigint "registered_by_id", null: false
    t.bigint "approved_by_id"
    t.datetime "approved_at"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["approved_by_id"], name: "index_enterprise_monitoring_profiles_on_approved_by_id"
    t.index ["code"], name: "index_enterprise_monitoring_profiles_on_code", unique: true
    t.index ["registered_by_id"], name: "index_enterprise_monitoring_profiles_on_registered_by_id"
    t.check_constraint "NOT active OR approved_by_id IS NOT NULL AND approved_at IS NOT NULL AND approved_by_id <> registered_by_id", name: "chk_monitoring_profile_approval"
    t.check_constraint "maximum_age_seconds >= 60 AND maximum_age_seconds <= 86400", name: "chk_monitoring_profile_age"
  end

  create_table "enterprise_monitoring_targets", force: :cascade do |t|
    t.bigint "enterprise_monitoring_profile_id", null: false
    t.bigint "cmdb_configuration_item_id", null: false
    t.bigint "authorised_by_id", null: false
    t.boolean "active", default: true, null: false
    t.text "rationale", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["authorised_by_id"], name: "index_enterprise_monitoring_targets_on_authorised_by_id"
    t.index ["cmdb_configuration_item_id"], name: "idx_em_targets_ci"
    t.index ["enterprise_monitoring_profile_id", "cmdb_configuration_item_id"], name: "idx_em_target_identity", unique: true
    t.index ["enterprise_monitoring_profile_id"], name: "idx_em_targets_profile"
  end

  create_table "enterprise_operational_events", force: :cascade do |t|
    t.bigint "enterprise_collection_execution_id", null: false
    t.bigint "enterprise_monitoring_target_id", null: false
    t.string "source_event_id", null: false
    t.string "source", null: false
    t.string "severity", null: false
    t.string "category", null: false
    t.text "message", null: false
    t.string "fingerprint", null: false
    t.datetime "occurred_at", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["enterprise_collection_execution_id"], name: "idx_eoe_execution"
    t.index ["enterprise_monitoring_target_id", "fingerprint"], name: "idx_eoe_fingerprint", unique: true
    t.index ["enterprise_monitoring_target_id"], name: "idx_eoe_target"
    t.index ["occurred_at"], name: "index_enterprise_operational_events_on_occurred_at"
  end

  create_table "enterprise_release_changes", force: :cascade do |t|
    t.bigint "enterprise_release_id", null: false
    t.bigint "change_request_id", null: false
    t.bigint "linked_by_id", null: false
    t.text "rationale", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["change_request_id"], name: "index_enterprise_release_changes_on_change_request_id"
    t.index ["enterprise_release_id", "change_request_id"], name: "idx_release_unique_change", unique: true
    t.index ["enterprise_release_id"], name: "index_enterprise_release_changes_on_enterprise_release_id"
    t.index ["linked_by_id"], name: "index_enterprise_release_changes_on_linked_by_id"
  end

  create_table "enterprise_release_events", force: :cascade do |t|
    t.bigint "enterprise_release_id", null: false
    t.bigint "actor_id", null: false
    t.string "action", null: false
    t.text "evidence", null: false
    t.jsonb "previous_values", default: {}, null: false
    t.jsonb "new_values", default: {}, null: false
    t.datetime "occurred_at", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["actor_id"], name: "index_enterprise_release_events_on_actor_id"
    t.index ["enterprise_release_id", "occurred_at"], name: "idx_release_event_history"
    t.index ["enterprise_release_id"], name: "index_enterprise_release_events_on_enterprise_release_id"
  end

  create_table "enterprise_releases", force: :cascade do |t|
    t.string "release_number", null: false
    t.string "name", limit: 200, null: false
    t.string "version", limit: 100, null: false
    t.string "release_type", null: false
    t.string "status", default: "Draft", null: false
    t.text "description", null: false
    t.bigint "owner_id", null: false
    t.text "deployment_plan"
    t.text "test_plan"
    t.text "rollback_plan"
    t.text "success_criteria"
    t.datetime "planned_start_at"
    t.datetime "planned_end_at"
    t.datetime "deployment_started_at"
    t.datetime "deployment_completed_at"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["owner_id"], name: "index_enterprise_releases_on_owner_id"
    t.index ["release_number"], name: "index_enterprise_releases_on_release_number", unique: true
    t.index ["release_type"], name: "index_enterprise_releases_on_release_type"
    t.index ["status"], name: "index_enterprise_releases_on_status"
    t.check_constraint "(status::text <> ALL (ARRAY['Deployed'::character varying, 'RolledBack'::character varying]::text[])) OR deployment_completed_at IS NOT NULL", name: "chk_enterprise_release_completed"
    t.check_constraint "(status::text <> ALL (ARRAY['Deploying'::character varying, 'Deployed'::character varying, 'Failed'::character varying, 'RolledBack'::character varying]::text[])) OR deployment_started_at IS NOT NULL", name: "chk_enterprise_release_started"
    t.check_constraint "(status::text = ANY (ARRAY['Draft'::character varying, 'Cancelled'::character varying]::text[])) OR planned_start_at IS NOT NULL AND planned_end_at IS NOT NULL AND deployment_plan IS NOT NULL AND test_plan IS NOT NULL AND rollback_plan IS NOT NULL AND success_criteria IS NOT NULL", name: "chk_enterprise_release_plan"
    t.check_constraint "planned_end_at IS NULL OR planned_start_at IS NOT NULL AND planned_end_at > planned_start_at", name: "chk_enterprise_release_period"
    t.check_constraint "release_type::text = ANY (ARRAY['Major'::character varying, 'Minor'::character varying, 'Patch'::character varying, 'Emergency'::character varying]::text[])", name: "chk_enterprise_release_type"
    t.check_constraint "status::text = ANY (ARRAY['Draft'::character varying, 'Planned'::character varying, 'Ready'::character varying, 'Deploying'::character varying, 'Deployed'::character varying, 'Failed'::character varying, 'RolledBack'::character varying, 'Cancelled'::character varying]::text[])", name: "chk_enterprise_release_status"
  end

  create_table "enterprise_telemetry_samples", force: :cascade do |t|
    t.bigint "enterprise_monitoring_target_id", null: false
    t.bigint "imported_by_id", null: false
    t.string "platform", null: false
    t.string "collector_code", null: false
    t.string "execution_id", null: false
    t.string "metric_name", null: false
    t.string "dimension", default: "", null: false
    t.string "unit", null: false
    t.decimal "metric_value", precision: 24, scale: 6, null: false
    t.datetime "observed_at", null: false
    t.string "source_sha256", null: false
    t.jsonb "metadata", default: {}, null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["enterprise_monitoring_target_id", "collector_code", "execution_id", "metric_name", "dimension"], name: "idx_ets_sample_identity", unique: true
    t.index ["enterprise_monitoring_target_id", "observed_at"], name: "idx_ets_chronology"
    t.index ["enterprise_monitoring_target_id"], name: "idx_ets_target"
    t.index ["imported_by_id"], name: "index_enterprise_telemetry_samples_on_imported_by_id"
    t.check_constraint "metric_value >= 0::numeric", name: "chk_ets_nonnegative"
    t.check_constraint "platform::text = ANY (ARRAY['Windows'::character varying, 'Linux'::character varying, 'HyperV'::character varying, 'Network'::character varying]::text[])", name: "chk_ets_platform"
  end

  create_table "grc_assurance_events", force: :cascade do |t|
    t.bigint "grc_control_id", null: false
    t.bigint "grc_finding_id"
    t.bigint "actor_id", null: false
    t.string "action", null: false
    t.text "rationale", null: false
    t.jsonb "previous_values", default: {}, null: false
    t.jsonb "new_values", default: {}, null: false
    t.datetime "occurred_at", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["actor_id"], name: "index_grc_assurance_events_on_actor_id"
    t.index ["grc_control_id"], name: "index_grc_assurance_events_on_grc_control_id"
    t.index ["grc_finding_id"], name: "index_grc_assurance_events_on_grc_finding_id"
  end

  create_table "grc_assurance_reviews", force: :cascade do |t|
    t.bigint "grc_control_test_id", null: false
    t.bigint "reviewed_by_id", null: false
    t.string "decision", null: false
    t.text "rationale", null: false
    t.datetime "reviewed_at", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["grc_control_test_id"], name: "index_grc_assurance_reviews_on_grc_control_test_id", unique: true
    t.index ["reviewed_by_id"], name: "index_grc_assurance_reviews_on_reviewed_by_id"
    t.check_constraint "decision::text = ANY (ARRAY['Approved'::character varying, 'Rejected'::character varying]::text[])", name: "grc_assurance_decision"
  end

  create_table "grc_control_assessments", force: :cascade do |t|
    t.bigint "grc_control_id", null: false
    t.bigint "assessed_by_id", null: false
    t.string "design_adequacy", null: false
    t.string "implementation_status", null: false
    t.text "rationale", null: false
    t.text "evidence", null: false
    t.text "limitations", null: false
    t.datetime "assessed_at", null: false
    t.jsonb "control_snapshot", default: {}, null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["assessed_by_id"], name: "index_grc_control_assessments_on_assessed_by_id"
    t.index ["grc_control_id", "assessed_at"], name: "idx_grc_control_assessment_history"
    t.index ["grc_control_id"], name: "index_grc_control_assessments_on_grc_control_id"
    t.check_constraint "design_adequacy::text = ANY (ARRAY['Adequate'::character varying, 'PartiallyAdequate'::character varying, 'Inadequate'::character varying, 'NotAssessed'::character varying]::text[])", name: "grc_control_design_valid"
    t.check_constraint "implementation_status::text = ANY (ARRAY['Implemented'::character varying, 'PartiallyImplemented'::character varying, 'NotImplemented'::character varying, 'NotVerified'::character varying]::text[])", name: "grc_control_implementation_valid"
  end

  create_table "grc_control_events", force: :cascade do |t|
    t.bigint "grc_control_id", null: false
    t.bigint "actor_id", null: false
    t.string "action", null: false
    t.text "rationale", null: false
    t.jsonb "previous_values", default: {}, null: false
    t.jsonb "new_values", default: {}, null: false
    t.datetime "occurred_at", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["actor_id"], name: "index_grc_control_events_on_actor_id"
    t.index ["grc_control_id", "occurred_at"], name: "idx_grc_control_event_history"
    t.index ["grc_control_id"], name: "index_grc_control_events_on_grc_control_id"
  end

  create_table "grc_control_test_plans", force: :cascade do |t|
    t.bigint "grc_control_id", null: false
    t.bigint "tester_id", null: false
    t.bigint "created_by_id", null: false
    t.bigint "approved_by_id"
    t.string "name", null: false
    t.string "frequency", null: false
    t.string "status", default: "Draft", null: false
    t.text "objective", null: false
    t.text "procedure", null: false
    t.text "sampling_method", null: false
    t.text "success_criteria", null: false
    t.datetime "next_test_at", null: false
    t.datetime "approved_at"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["approved_by_id"], name: "index_grc_control_test_plans_on_approved_by_id"
    t.index ["created_by_id"], name: "index_grc_control_test_plans_on_created_by_id"
    t.index ["grc_control_id"], name: "index_grc_control_test_plans_on_grc_control_id"
    t.index ["status", "next_test_at"], name: "index_grc_control_test_plans_on_status_and_next_test_at"
    t.index ["tester_id"], name: "index_grc_control_test_plans_on_tester_id"
    t.check_constraint "frequency::text = ANY (ARRAY['Monthly'::character varying, 'Quarterly'::character varying, 'SemiAnnual'::character varying, 'Annually'::character varying, 'EventDriven'::character varying]::text[])", name: "grc_test_plan_frequency"
    t.check_constraint "status::text <> 'Approved'::text OR approved_by_id IS NOT NULL AND approved_at IS NOT NULL AND approved_by_id <> created_by_id AND approved_by_id <> tester_id", name: "grc_test_plan_approval"
    t.check_constraint "status::text = ANY (ARRAY['Draft'::character varying, 'Approved'::character varying, 'Retired'::character varying]::text[])", name: "grc_test_plan_status"
  end

  create_table "grc_control_tests", force: :cascade do |t|
    t.bigint "grc_control_test_plan_id", null: false
    t.bigint "performed_by_id", null: false
    t.string "test_number", null: false
    t.date "period_start", null: false
    t.date "period_end", null: false
    t.integer "population_size", null: false
    t.integer "sample_size", null: false
    t.integer "exception_count", null: false
    t.string "result", null: false
    t.text "evidence", null: false
    t.text "conclusion", null: false
    t.text "limitations", null: false
    t.datetime "performed_at", null: false
    t.jsonb "plan_snapshot", default: {}, null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["grc_control_test_plan_id"], name: "index_grc_control_tests_on_grc_control_test_plan_id"
    t.index ["performed_by_id"], name: "index_grc_control_tests_on_performed_by_id"
    t.index ["test_number"], name: "index_grc_control_tests_on_test_number", unique: true
    t.check_constraint "period_end >= period_start", name: "grc_test_period_valid"
    t.check_constraint "population_size >= sample_size AND sample_size > 0 AND exception_count >= 0 AND exception_count <= sample_size", name: "grc_test_sample_valid"
    t.check_constraint "result::text <> 'Effective'::text OR exception_count = 0", name: "grc_effective_test_exceptions"
    t.check_constraint "result::text = ANY (ARRAY['Effective'::character varying, 'PartiallyEffective'::character varying, 'Ineffective'::character varying, 'Inconclusive'::character varying]::text[])", name: "grc_test_result_valid"
  end

  create_table "grc_controls", force: :cascade do |t|
    t.string "control_number", null: false
    t.string "name", null: false
    t.text "description", null: false
    t.text "objective", null: false
    t.bigint "owner_id", null: false
    t.bigint "registered_by_id", null: false
    t.bigint "approved_by_id"
    t.string "control_nature", null: false
    t.string "execution_method", null: false
    t.string "frequency", null: false
    t.string "status", default: "Draft", null: false
    t.boolean "key_control", default: false, null: false
    t.text "execution_procedure", null: false
    t.text "evidence_requirements", null: false
    t.datetime "approved_at"
    t.datetime "next_review_at"
    t.datetime "retired_at"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["approved_by_id"], name: "index_grc_controls_on_approved_by_id"
    t.index ["control_number"], name: "index_grc_controls_on_control_number", unique: true
    t.index ["next_review_at"], name: "index_grc_controls_on_next_review_at"
    t.index ["owner_id"], name: "index_grc_controls_on_owner_id"
    t.index ["registered_by_id"], name: "index_grc_controls_on_registered_by_id"
    t.index ["status"], name: "index_grc_controls_on_status"
    t.check_constraint "approved_by_id IS NULL OR approved_by_id <> owner_id AND approved_by_id <> registered_by_id", name: "grc_control_independent_approval"
    t.check_constraint "control_nature::text = ANY (ARRAY['Preventive'::character varying, 'Detective'::character varying, 'Corrective'::character varying]::text[])", name: "grc_control_nature_valid"
    t.check_constraint "execution_method::text = ANY (ARRAY['Manual'::character varying, 'Automated'::character varying, 'Hybrid'::character varying]::text[])", name: "grc_control_execution_valid"
    t.check_constraint "frequency::text = ANY (ARRAY['Continuous'::character varying, 'Daily'::character varying, 'Weekly'::character varying, 'Monthly'::character varying, 'Quarterly'::character varying, 'Annually'::character varying, 'EventDriven'::character varying]::text[])", name: "grc_control_frequency_valid"
    t.check_constraint "status::text <> 'Active'::text OR approved_by_id IS NOT NULL AND approved_at IS NOT NULL AND next_review_at IS NOT NULL", name: "grc_control_activation_evidence"
    t.check_constraint "status::text <> 'Retired'::text OR retired_at IS NOT NULL", name: "grc_control_retirement_evidence"
    t.check_constraint "status::text = ANY (ARRAY['Draft'::character varying, 'Active'::character varying, 'Suspended'::character varying, 'Retired'::character varying]::text[])", name: "grc_control_status_valid"
  end

  create_table "grc_findings", force: :cascade do |t|
    t.bigint "grc_control_id", null: false
    t.bigint "grc_control_test_id", null: false
    t.bigint "owner_id", null: false
    t.bigint "raised_by_id", null: false
    t.bigint "closed_by_id"
    t.bigint "retest_id"
    t.string "finding_number", null: false
    t.string "title", null: false
    t.string "severity", null: false
    t.string "status", default: "Open", null: false
    t.text "description", null: false
    t.text "root_cause"
    t.text "closure_rationale"
    t.datetime "due_at", null: false
    t.datetime "closed_at"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["closed_by_id"], name: "index_grc_findings_on_closed_by_id"
    t.index ["finding_number"], name: "index_grc_findings_on_finding_number", unique: true
    t.index ["grc_control_id"], name: "index_grc_findings_on_grc_control_id"
    t.index ["grc_control_test_id"], name: "index_grc_findings_on_grc_control_test_id", unique: true
    t.index ["owner_id"], name: "index_grc_findings_on_owner_id"
    t.index ["raised_by_id"], name: "index_grc_findings_on_raised_by_id"
    t.index ["retest_id"], name: "index_grc_findings_on_retest_id"
    t.index ["status", "due_at"], name: "index_grc_findings_on_status_and_due_at"
    t.check_constraint "severity::text = ANY (ARRAY['Low'::character varying, 'Medium'::character varying, 'High'::character varying, 'Critical'::character varying]::text[])", name: "grc_finding_severity"
    t.check_constraint "status::text <> 'Closed'::text OR closed_by_id IS NOT NULL AND closed_at IS NOT NULL AND retest_id IS NOT NULL AND closure_rationale IS NOT NULL AND closed_by_id <> owner_id", name: "grc_finding_closure_evidence"
    t.check_constraint "status::text = ANY (ARRAY['Open'::character varying, 'Remediation'::character varying, 'PendingRetest'::character varying, 'Closed'::character varying]::text[])", name: "grc_finding_status"
  end

  create_table "grc_remediation_actions", force: :cascade do |t|
    t.bigint "grc_finding_id", null: false
    t.bigint "assigned_to_id", null: false
    t.bigint "created_by_id", null: false
    t.text "description", null: false
    t.text "success_criteria", null: false
    t.string "status", default: "Open", null: false
    t.datetime "due_at", null: false
    t.text "completion_evidence"
    t.datetime "completed_at"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["assigned_to_id"], name: "index_grc_remediation_actions_on_assigned_to_id"
    t.index ["created_by_id"], name: "index_grc_remediation_actions_on_created_by_id"
    t.index ["grc_finding_id"], name: "index_grc_remediation_actions_on_grc_finding_id"
    t.index ["status", "due_at"], name: "index_grc_remediation_actions_on_status_and_due_at"
    t.check_constraint "status::text <> 'Completed'::text OR completed_at IS NOT NULL AND completion_evidence IS NOT NULL", name: "grc_remediation_completion"
    t.check_constraint "status::text = ANY (ARRAY['Open'::character varying, 'Completed'::character varying]::text[])", name: "grc_remediation_status"
  end

  create_table "grc_risk_acceptances", force: :cascade do |t|
    t.bigint "grc_risk_id", null: false
    t.bigint "grc_risk_assessment_id", null: false
    t.bigint "grc_risk_authority_id", null: false
    t.bigint "decided_by_id", null: false
    t.string "decision", null: false
    t.text "rationale", null: false
    t.datetime "decided_at", null: false
    t.datetime "expires_at"
    t.jsonb "authority_snapshot", default: {}, null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["decided_by_id"], name: "index_grc_risk_acceptances_on_decided_by_id"
    t.index ["grc_risk_assessment_id"], name: "index_grc_risk_acceptances_on_grc_risk_assessment_id"
    t.index ["grc_risk_authority_id"], name: "index_grc_risk_acceptances_on_grc_risk_authority_id"
    t.index ["grc_risk_id"], name: "index_grc_risk_acceptances_on_grc_risk_id"
    t.check_constraint "decision::text <> 'Accepted'::text OR expires_at IS NOT NULL AND expires_at > decided_at", name: "grc_acceptance_expiry"
    t.check_constraint "decision::text = ANY (ARRAY['Accepted'::character varying, 'Rejected'::character varying]::text[])", name: "grc_acceptance_decision"
  end

  create_table "grc_risk_appetites", force: :cascade do |t|
    t.bigint "grc_risk_category_id", null: false
    t.bigint "approved_by_id"
    t.integer "appetite_score", null: false
    t.integer "tolerance_score", null: false
    t.string "status", default: "Draft", null: false
    t.text "rationale", null: false
    t.datetime "approved_at"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["approved_by_id"], name: "index_grc_risk_appetites_on_approved_by_id"
    t.index ["grc_risk_category_id"], name: "idx_grc_one_approved_appetite", unique: true, where: "((status)::text = 'Approved'::text)"
    t.index ["grc_risk_category_id"], name: "index_grc_risk_appetites_on_grc_risk_category_id"
    t.check_constraint "appetite_score >= 1 AND appetite_score <= 25 AND tolerance_score >= appetite_score AND tolerance_score <= 25", name: "grc_appetite_thresholds"
    t.check_constraint "status::text <> 'Approved'::text OR approved_by_id IS NOT NULL AND approved_at IS NOT NULL", name: "grc_appetite_approval"
    t.check_constraint "status::text = ANY (ARRAY['Draft'::character varying, 'Approved'::character varying, 'Retired'::character varying]::text[])", name: "grc_appetite_status"
  end

  create_table "grc_risk_assessments", force: :cascade do |t|
    t.bigint "grc_risk_id", null: false
    t.bigint "assessed_by_id", null: false
    t.integer "inherent_likelihood", null: false
    t.integer "inherent_impact", null: false
    t.integer "inherent_score", null: false
    t.string "inherent_level", null: false
    t.integer "residual_likelihood", null: false
    t.integer "residual_impact", null: false
    t.integer "residual_score", null: false
    t.string "residual_level", null: false
    t.text "rationale", null: false
    t.text "existing_controls", null: false
    t.text "evidence", null: false
    t.datetime "assessed_at", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["assessed_by_id"], name: "index_grc_risk_assessments_on_assessed_by_id"
    t.index ["grc_risk_id"], name: "index_grc_risk_assessments_on_grc_risk_id"
    t.check_constraint "inherent_level::text =\nCASE\n    WHEN inherent_score >= 20 THEN 'Critical'::text\n    WHEN inherent_score >= 12 THEN 'High'::text\n    WHEN inherent_score >= 5 THEN 'Medium'::text\n    ELSE 'Low'::text\nEND", name: "grc_inherent_classification"
    t.check_constraint "inherent_likelihood >= 1 AND inherent_likelihood <= 5 AND inherent_impact >= 1 AND inherent_impact <= 5", name: "grc_inherent_dimensions"
    t.check_constraint "inherent_score = (inherent_likelihood * inherent_impact)", name: "grc_inherent_score"
    t.check_constraint "residual_level::text =\nCASE\n    WHEN residual_score >= 20 THEN 'Critical'::text\n    WHEN residual_score >= 12 THEN 'High'::text\n    WHEN residual_score >= 5 THEN 'Medium'::text\n    ELSE 'Low'::text\nEND", name: "grc_residual_classification"
    t.check_constraint "residual_likelihood >= 1 AND residual_likelihood <= 5 AND residual_impact >= 1 AND residual_impact <= 5", name: "grc_residual_dimensions"
    t.check_constraint "residual_score = (residual_likelihood * residual_impact)", name: "grc_residual_score"
  end

  create_table "grc_risk_authorities", force: :cascade do |t|
    t.bigint "user_id", null: false
    t.bigint "configured_by_id", null: false
    t.integer "maximum_score", null: false
    t.boolean "active", default: false, null: false
    t.text "rationale", null: false
    t.datetime "valid_until", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["configured_by_id"], name: "index_grc_risk_authorities_on_configured_by_id"
    t.index ["user_id"], name: "idx_grc_active_authority", unique: true, where: "(active = true)"
    t.index ["user_id"], name: "index_grc_risk_authorities_on_user_id"
    t.check_constraint "maximum_score >= 1 AND maximum_score <= 25", name: "grc_authority_score"
    t.check_constraint "user_id <> configured_by_id", name: "grc_authority_independence"
  end

  create_table "grc_risk_business_services", force: :cascade do |t|
    t.bigint "grc_risk_id", null: false
    t.bigint "cmdb_business_service_id", null: false
    t.text "rationale", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["cmdb_business_service_id"], name: "index_grc_risk_business_services_on_cmdb_business_service_id"
    t.index ["grc_risk_id", "cmdb_business_service_id"], name: "idx_grc_risk_business_services_unique", unique: true
    t.index ["grc_risk_id"], name: "index_grc_risk_business_services_on_grc_risk_id"
  end

  create_table "grc_risk_categories", force: :cascade do |t|
    t.string "code", null: false
    t.string "name", null: false
    t.text "description", null: false
    t.boolean "active", default: false, null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["code"], name: "index_grc_risk_categories_on_code", unique: true
  end

  create_table "grc_risk_changes", force: :cascade do |t|
    t.bigint "grc_risk_id", null: false
    t.bigint "change_request_id", null: false
    t.text "rationale", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["change_request_id"], name: "index_grc_risk_changes_on_change_request_id"
    t.index ["grc_risk_id", "change_request_id"], name: "idx_grc_risk_changes_unique", unique: true
    t.index ["grc_risk_id"], name: "index_grc_risk_changes_on_grc_risk_id"
  end

  create_table "grc_risk_configuration_items", force: :cascade do |t|
    t.bigint "grc_risk_id", null: false
    t.bigint "cmdb_configuration_item_id", null: false
    t.text "rationale", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["cmdb_configuration_item_id"], name: "idx_on_cmdb_configuration_item_id_0b48e35eb4"
    t.index ["grc_risk_id", "cmdb_configuration_item_id"], name: "idx_grc_risk_configuration_items_unique", unique: true
    t.index ["grc_risk_id"], name: "index_grc_risk_configuration_items_on_grc_risk_id"
  end

  create_table "grc_risk_controls", force: :cascade do |t|
    t.bigint "grc_risk_id", null: false
    t.bigint "grc_control_id", null: false
    t.bigint "mapped_by_id", null: false
    t.string "coverage", null: false
    t.string "status", default: "Proposed", null: false
    t.text "rationale", null: false
    t.bigint "approved_by_id"
    t.datetime "approved_at"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["approved_by_id"], name: "index_grc_risk_controls_on_approved_by_id"
    t.index ["grc_control_id"], name: "index_grc_risk_controls_on_grc_control_id"
    t.index ["grc_risk_id", "grc_control_id"], name: "idx_grc_unique_risk_control", unique: true
    t.index ["grc_risk_id"], name: "index_grc_risk_controls_on_grc_risk_id"
    t.index ["mapped_by_id"], name: "index_grc_risk_controls_on_mapped_by_id"
    t.check_constraint "coverage::text = ANY (ARRAY['Primary'::character varying, 'Supporting'::character varying, 'Compensating'::character varying]::text[])", name: "grc_control_coverage_valid"
    t.check_constraint "status::text <> 'Approved'::text OR approved_by_id IS NOT NULL AND approved_at IS NOT NULL AND approved_by_id <> mapped_by_id", name: "grc_control_mapping_approval"
    t.check_constraint "status::text = ANY (ARRAY['Proposed'::character varying, 'Approved'::character varying, 'Withdrawn'::character varying]::text[])", name: "grc_control_mapping_status_valid"
  end

  create_table "grc_risk_events", force: :cascade do |t|
    t.bigint "grc_risk_id", null: false
    t.bigint "actor_id", null: false
    t.string "action", null: false
    t.text "rationale", null: false
    t.jsonb "previous_values", default: {}, null: false
    t.jsonb "new_values", default: {}, null: false
    t.datetime "occurred_at", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["actor_id"], name: "index_grc_risk_events_on_actor_id"
    t.index ["grc_risk_id", "occurred_at"], name: "idx_grc_risk_event_history"
    t.index ["grc_risk_id"], name: "index_grc_risk_events_on_grc_risk_id"
  end

  create_table "grc_risk_tickets", force: :cascade do |t|
    t.bigint "grc_risk_id", null: false
    t.bigint "itsm_ticket_id", null: false
    t.text "rationale", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["grc_risk_id", "itsm_ticket_id"], name: "idx_grc_risk_tickets_unique", unique: true
    t.index ["grc_risk_id"], name: "index_grc_risk_tickets_on_grc_risk_id"
    t.index ["itsm_ticket_id"], name: "index_grc_risk_tickets_on_itsm_ticket_id"
  end

  create_table "grc_risk_treatments", force: :cascade do |t|
    t.bigint "grc_risk_id", null: false
    t.bigint "assigned_to_id", null: false
    t.string "strategy", null: false
    t.string "status", default: "Planned", null: false
    t.text "description", null: false
    t.text "success_criteria", null: false
    t.text "completion_evidence"
    t.datetime "due_at", null: false
    t.datetime "completed_at"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["assigned_to_id"], name: "index_grc_risk_treatments_on_assigned_to_id"
    t.index ["grc_risk_id"], name: "index_grc_risk_treatments_on_grc_risk_id"
    t.check_constraint "status::text <> 'Completed'::text OR completed_at IS NOT NULL AND completion_evidence IS NOT NULL AND length(btrim(completion_evidence)) >= 10", name: "grc_treatment_completion"
    t.check_constraint "status::text = ANY (ARRAY['Planned'::character varying, 'InProgress'::character varying, 'Completed'::character varying, 'Cancelled'::character varying]::text[])", name: "grc_treatment_status"
    t.check_constraint "strategy::text = ANY (ARRAY['Avoid'::character varying, 'Mitigate'::character varying, 'Transfer'::character varying, 'Accept'::character varying]::text[])", name: "grc_treatment_strategy"
  end

  create_table "grc_risks", force: :cascade do |t|
    t.string "risk_number", null: false
    t.string "title", null: false
    t.text "description", null: false
    t.text "cause", null: false
    t.text "consequence", null: false
    t.string "status", default: "Identified", null: false
    t.bigint "grc_risk_category_id", null: false
    t.bigint "owner_id", null: false
    t.bigint "registered_by_id", null: false
    t.datetime "identified_at", null: false
    t.datetime "next_review_at"
    t.datetime "closed_at"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["grc_risk_category_id"], name: "index_grc_risks_on_grc_risk_category_id"
    t.index ["owner_id"], name: "index_grc_risks_on_owner_id"
    t.index ["registered_by_id"], name: "index_grc_risks_on_registered_by_id"
    t.index ["risk_number"], name: "index_grc_risks_on_risk_number", unique: true
    t.index ["status", "next_review_at"], name: "index_grc_risks_on_status_and_next_review_at"
    t.check_constraint "(status::text = 'Closed'::text) = (closed_at IS NOT NULL)", name: "grc_risk_closure_consistency"
    t.check_constraint "status::text = ANY (ARRAY['Identified'::character varying, 'Assessed'::character varying, 'Treatment'::character varying, 'PendingAcceptance'::character varying, 'Accepted'::character varying, 'Closed'::character varying]::text[])", name: "grc_risk_valid_status"
  end

  create_table "infrastructure_assets", force: :cascade do |t|
    t.string "hostname", null: false
    t.string "fqdn"
    t.string "ip_address"
    t.string "asset_type", null: false
    t.string "operating_system"
    t.string "operating_system_version"
    t.string "environment", default: "Production", null: false
    t.string "location"
    t.string "business_function"
    t.string "status", default: "Active", null: false
    t.string "source", default: "Manual", null: false
    t.string "ad_object_guid"
    t.string "ad_distinguished_name"
    t.datetime "last_ad_sync_at"
    t.text "description"
    t.text "notes"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.string "dns_status"
    t.string "resolved_ip_address"
    t.string "icmp_status"
    t.float "icmp_response_ms"
    t.datetime "last_connectivity_check_at"
    t.text "connectivity_error"
    t.bigint "directory_domain_id"
    t.bigint "directory_site_id"
    t.bigint "directory_subnet_id"
    t.string "ad_computer_account_name", limit: 256
    t.boolean "ad_enabled"
    t.datetime "ad_last_logon_at"
    t.string "ad_object_sid", limit: 255
    t.bigint "ad_user_account_control"
    t.string "ad_operating_system_service_pack", limit: 255
    t.datetime "ad_created_at"
    t.datetime "ad_changed_at"
    t.datetime "first_directory_discovered_at"
    t.datetime "last_directory_discovered_at"
    t.string "directory_discovery_status", limit: 20, default: "Pending", null: false
    t.text "directory_discovery_error"
    t.bigint "directory_discovery_run_id"
    t.string "availability_monitoring_override", default: "Inherit", null: false
    t.datetime "availability_policy_changed_at"
    t.index "lower((fqdn)::text)", name: "index_infrastructure_assets_on_lower_fqdn", unique: true, where: "((fqdn IS NOT NULL) AND ((fqdn)::text <> ''::text))"
    t.index ["ad_enabled"], name: "index_infrastructure_assets_on_ad_enabled"
    t.index ["ad_object_guid"], name: "index_infrastructure_assets_on_ad_object_guid", unique: true
    t.index ["asset_type"], name: "index_infrastructure_assets_on_asset_type"
    t.index ["directory_discovery_run_id"], name: "idx_infra_assets_discovery_run"
    t.index ["directory_discovery_status"], name: "idx_infra_assets_discovery_status"
    t.index ["directory_domain_id", "ad_computer_account_name"], name: "idx_infra_assets_domain_account"
    t.index ["directory_domain_id", "ad_object_sid"], name: "idx_infra_assets_domain_sid", unique: true, where: "((directory_domain_id IS NOT NULL) AND (ad_object_sid IS NOT NULL))"
    t.index ["directory_domain_id", "hostname"], name: "idx_infra_assets_domain_hostname"
    t.index ["directory_domain_id", "status"], name: "idx_infra_assets_domain_status"
    t.index ["directory_domain_id"], name: "index_infrastructure_assets_on_directory_domain_id"
    t.index ["directory_site_id", "status"], name: "idx_infra_assets_site_status"
    t.index ["directory_site_id"], name: "index_infrastructure_assets_on_directory_site_id"
    t.index ["directory_subnet_id"], name: "index_infrastructure_assets_on_directory_subnet_id"
    t.index ["environment"], name: "index_infrastructure_assets_on_environment"
    t.index ["hostname"], name: "index_infrastructure_assets_on_hostname"
    t.index ["last_ad_sync_at"], name: "index_infrastructure_assets_on_last_ad_sync_at"
    t.index ["last_directory_discovered_at"], name: "idx_infra_assets_last_discovered"
    t.index ["source"], name: "index_infrastructure_assets_on_source"
    t.index ["status"], name: "index_infrastructure_assets_on_status"
    t.check_constraint "ad_user_account_control IS NULL OR ad_user_account_control >= 0 AND ad_user_account_control <= '4294967295'::bigint", name: "chk_infra_ad_account_control"
    t.check_constraint "availability_monitoring_override::text = ANY (ARRAY['Inherit'::character varying, 'Enabled'::character varying, 'Excluded'::character varying]::text[])", name: "chk_infra_asset_availability_override"
    t.check_constraint "directory_discovery_status::text <> 'Successful'::text OR directory_domain_id IS NOT NULL AND ad_object_guid IS NOT NULL AND ad_object_sid IS NOT NULL AND first_directory_discovered_at IS NOT NULL AND last_directory_discovered_at IS NOT NULL", name: "chk_infra_successful_discovery"
    t.check_constraint "directory_discovery_status::text = ANY (ARRAY['Pending'::character varying, 'Successful'::character varying, 'Failed'::character varying]::text[])", name: "chk_infra_discovery_status"
    t.check_constraint "first_directory_discovered_at IS NULL OR last_directory_discovered_at IS NULL OR last_directory_discovered_at >= first_directory_discovered_at", name: "chk_infra_discovery_order"
  end

  create_table "infrastructure_availability_alerts", force: :cascade do |t|
    t.bigint "infrastructure_asset_id", null: false
    t.bigint "acknowledged_by_id"
    t.string "status", default: "Active", null: false
    t.datetime "first_detected_at", null: false
    t.datetime "last_observed_at", null: false
    t.datetime "acknowledged_at"
    t.datetime "cleared_at"
    t.decimal "last_availability_percentage", precision: 6, scale: 2
    t.decimal "threshold_percentage", precision: 6, scale: 2, null: false
    t.datetime "assessment_period_end", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["acknowledged_by_id"], name: "index_infrastructure_availability_alerts_on_acknowledged_by_id"
    t.index ["infrastructure_asset_id"], name: "idx_on_infrastructure_asset_id_1567814e28"
    t.index ["infrastructure_asset_id"], name: "index_availability_alerts_one_unresolved_per_asset", unique: true, where: "((status)::text = ANY ((ARRAY['Active'::character varying, 'Acknowledged'::character varying])::text[]))"
    t.index ["status", "last_observed_at"], name: "index_availability_alerts_status_observed"
  end

  create_table "infrastructure_availability_assessments", force: :cascade do |t|
    t.bigint "infrastructure_asset_id", null: false
    t.datetime "period_start", null: false
    t.datetime "period_end", null: false
    t.integer "total_checks", default: 0, null: false
    t.integer "reachable_checks", default: 0, null: false
    t.integer "unreachable_checks", default: 0, null: false
    t.integer "unknown_checks", default: 0, null: false
    t.decimal "availability_percentage", precision: 6, scale: 2
    t.decimal "threshold_percentage", precision: 6, scale: 2, null: false
    t.string "assessment_status", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["infrastructure_asset_id", "period_start", "period_end"], name: "index_infra_availability_assessments_unique_period", unique: true
    t.index ["period_end", "assessment_status"], name: "index_infra_availability_assessments_reporting"
  end

  create_table "infrastructure_availability_policy_changes", force: :cascade do |t|
    t.bigint "infrastructure_asset_id", null: false
    t.bigint "user_id", null: false
    t.string "previous_override", null: false
    t.string "new_override", null: false
    t.text "reason", null: false
    t.datetime "created_at", null: false
    t.index ["infrastructure_asset_id"], name: "idx_infra_availability_policy_changes_asset"
    t.index ["user_id"], name: "index_infrastructure_availability_policy_changes_on_user_id"
  end

  create_table "infrastructure_configuration_observations", force: :cascade do |t|
    t.bigint "infrastructure_configuration_run_id", null: false
    t.bigint "infrastructure_asset_id"
    t.string "target_hostname", null: false
    t.string "reported_fqdn"
    t.string "status", null: false
    t.string "identity_status", null: false
    t.datetime "observed_at", null: false
    t.jsonb "resources", default: [], null: false
    t.jsonb "component_checks", default: [], null: false
    t.jsonb "diagnostics", default: [], null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["infrastructure_asset_id"], name: "idx_ic_obs_asset"
    t.index ["infrastructure_configuration_run_id", "target_hostname"], name: "idx_ic_obs_run_target", unique: true
    t.index ["infrastructure_configuration_run_id"], name: "idx_ic_obs_run"
  end

  create_table "infrastructure_configuration_resources", force: :cascade do |t|
    t.bigint "infrastructure_asset_id", null: false
    t.bigint "last_discovery_run_id", null: false
    t.string "resource_type", null: false
    t.string "external_id", null: false
    t.string "name", null: false
    t.jsonb "properties", default: {}, null: false
    t.datetime "first_observed_at", null: false
    t.datetime "last_observed_at", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["infrastructure_asset_id", "resource_type", "external_id"], name: "idx_ic_res_identity", unique: true
    t.index ["infrastructure_asset_id"], name: "idx_ic_res_asset"
    t.index ["last_discovery_run_id"], name: "idx_ic_res_last_run"
    t.index ["resource_type"], name: "idx_ic_res_type"
  end

  create_table "infrastructure_configuration_runs", force: :cascade do |t|
    t.bigint "infrastructure_discovery_collector_id", null: false
    t.string "execution_identifier", null: false
    t.string "source_digest", null: false
    t.string "status", null: false
    t.datetime "started_at", null: false
    t.datetime "completed_at", null: false
    t.integer "targets_total", default: 0, null: false
    t.integer "targets_successful", default: 0, null: false
    t.integer "targets_partial", default: 0, null: false
    t.integer "targets_failed", default: 0, null: false
    t.integer "targets_quarantined", default: 0, null: false
    t.integer "resources_observed", default: 0, null: false
    t.integer "resources_reconciled", default: 0, null: false
    t.integer "resources_quarantined", default: 0, null: false
    t.jsonb "metadata", default: {}, null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["execution_identifier"], name: "idx_ic_runs_execution", unique: true
    t.index ["infrastructure_discovery_collector_id"], name: "idx_ic_runs_collector"
    t.index ["source_digest"], name: "idx_ic_runs_digest", unique: true
  end

  create_table "infrastructure_connectivity_results", force: :cascade do |t|
    t.bigint "infrastructure_asset_id", null: false
    t.bigint "infrastructure_monitoring_run_id"
    t.string "dns_status"
    t.string "resolved_ip_address"
    t.string "icmp_status"
    t.float "icmp_response_ms"
    t.text "connectivity_error"
    t.datetime "checked_at", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.boolean "availability_eligible", default: true, null: false
    t.index ["infrastructure_asset_id", "checked_at"], name: "index_connectivity_results_on_asset_and_checked_at"
    t.index ["infrastructure_asset_id"], name: "idx_on_infrastructure_asset_id_a336a50ee8"
    t.index ["infrastructure_monitoring_run_id"], name: "idx_on_infrastructure_monitoring_run_id_881504039e"
  end

  create_table "infrastructure_discovery_collectors", force: :cascade do |t|
    t.string "name", null: false
    t.string "collector_type", null: false
    t.string "status", default: "Active", null: false
    t.datetime "last_seen_at"
    t.jsonb "metadata", default: {}, null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["name"], name: "index_infrastructure_discovery_collectors_on_name", unique: true
  end

  create_table "infrastructure_discovery_targets", force: :cascade do |t|
    t.bigint "infrastructure_asset_id"
    t.string "hostname", null: false
    t.string "protocol", null: false
    t.integer "port", null: false
    t.string "target_type", null: false
    t.string "status", default: "Active", null: false
    t.boolean "discovery_enabled", default: false, null: false
    t.string "credential_reference"
    t.string "expected_machine_identity"
    t.datetime "last_discovered_at"
    t.jsonb "metadata", default: {}, null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["hostname", "protocol", "port"], name: "idx_infrastructure_discovery_target_identity", unique: true
    t.index ["infrastructure_asset_id"], name: "idx_on_infrastructure_asset_id_1ab4467401"
    t.index ["status", "discovery_enabled"], name: "idx_infrastructure_discovery_target_readiness"
    t.check_constraint "port >= 1 AND port <= 65535", name: "chk_discovery_target_port"
  end

  create_table "infrastructure_incident_events", force: :cascade do |t|
    t.bigint "infrastructure_incident_id", null: false
    t.bigint "user_id"
    t.string "event_type", null: false
    t.text "details"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["infrastructure_incident_id", "created_at"], name: "index_incident_events_on_incident_and_created"
    t.index ["infrastructure_incident_id"], name: "idx_on_infrastructure_incident_id_34a5b2e0a0"
    t.index ["user_id"], name: "index_infrastructure_incident_events_on_user_id"
  end

  create_table "infrastructure_incidents", force: :cascade do |t|
    t.bigint "infrastructure_asset_id", null: false
    t.string "incident_type", default: "ICMP Connectivity", null: false
    t.string "severity", default: "Critical", null: false
    t.string "status", default: "Open", null: false
    t.text "description"
    t.datetime "first_detected_at", null: false
    t.datetime "last_observed_at", null: false
    t.integer "consecutive_failures", default: 3, null: false
    t.datetime "resolved_at"
    t.string "resolution_reason"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.bigint "assigned_to_id"
    t.bigint "acknowledged_by_id"
    t.bigint "resolved_by_id"
    t.datetime "acknowledged_at"
    t.text "resolution_note"
    t.boolean "suppress_until_recovery", default: false, null: false
    t.index ["acknowledged_by_id"], name: "index_infrastructure_incidents_on_acknowledged_by_id"
    t.index ["assigned_to_id"], name: "index_infrastructure_incidents_on_assigned_to_id"
    t.index ["infrastructure_asset_id", "incident_type"], name: "index_incidents_one_unresolved_per_asset_type", unique: true, where: "((status)::text = ANY ((ARRAY['Open'::character varying, 'Acknowledged'::character varying])::text[]))"
    t.index ["infrastructure_asset_id"], name: "index_infrastructure_incidents_on_infrastructure_asset_id"
    t.index ["resolved_by_id"], name: "index_infrastructure_incidents_on_resolved_by_id"
    t.index ["status", "last_observed_at"], name: "index_infrastructure_incidents_on_status_and_observed"
  end

  create_table "infrastructure_monitoring_runs", force: :cascade do |t|
    t.string "status", default: "Queued", null: false
    t.integer "total_assets", default: 0, null: false
    t.integer "processed_assets", default: 0, null: false
    t.integer "reachable_assets", default: 0, null: false
    t.integer "unreachable_assets", default: 0, null: false
    t.integer "unknown_assets", default: 0, null: false
    t.integer "failed_checks", default: 0, null: false
    t.datetime "started_at"
    t.datetime "completed_at"
    t.text "error_message"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.datetime "heartbeat_at"
    t.string "active_job_id"
    t.string "execution_token"
    t.integer "skipped_assets", default: 0, null: false
    t.index "(\nCASE\n    WHEN ((status)::text = ANY ((ARRAY['Queued'::character varying, 'Running'::character varying])::text[])) THEN 1\n    ELSE NULL::integer\nEND)", name: "index_infrastructure_monitoring_runs_one_active", unique: true
    t.index ["active_job_id"], name: "index_infrastructure_monitoring_runs_on_active_job_id", unique: true
    t.index ["created_at"], name: "index_infrastructure_monitoring_runs_on_created_at"
    t.index ["execution_token"], name: "index_monitoring_runs_on_execution_token", unique: true
    t.index ["status"], name: "index_infrastructure_monitoring_runs_on_status"
    t.check_constraint "skipped_assets >= 0", name: "chk_infra_run_skipped_assets"
  end

  create_table "infrastructure_notification_attempts", force: :cascade do |t|
    t.bigint "infrastructure_notification_id", null: false
    t.string "status", null: false
    t.datetime "attempted_at", null: false
    t.string "provider_message_id"
    t.string "error_class"
    t.text "error_message"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["attempted_at"], name: "idx_notification_attempts_attempted_at"
    t.index ["infrastructure_notification_id"], name: "idx_notification_attempts_notification"
    t.index ["status"], name: "idx_notification_attempts_status"
  end

  create_table "infrastructure_notification_legal_hold_events", force: :cascade do |t|
    t.bigint "notification_legal_hold_id", null: false
    t.string "action", null: false
    t.string "actor", null: false
    t.text "justification", null: false
    t.datetime "created_at", null: false
    t.index ["notification_legal_hold_id"], name: "idx_herga_hold_events_hold"
    t.check_constraint "length(btrim(justification)) > 0 AND length(btrim(actor::text)) > 0", name: "chk_herga_hold_event_evidence"
  end

  create_table "infrastructure_notification_legal_holds", force: :cascade do |t|
    t.bigint "infrastructure_notification_id", null: false
    t.string "reference", null: false
    t.text "reason", null: false
    t.string "placed_by", null: false
    t.datetime "placed_at", null: false
    t.string "released_by"
    t.datetime "released_at"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["infrastructure_notification_id", "released_at"], name: "idx_herga_legal_holds_active"
    t.index ["reference"], name: "idx_herga_legal_holds_reference", unique: true
    t.check_constraint "released_at IS NULL AND released_by IS NULL OR released_at IS NOT NULL AND released_by IS NOT NULL", name: "chk_herga_legal_hold_release"
  end

  create_table "infrastructure_notification_retention_events", force: :cascade do |t|
    t.bigint "notification_retention_policy_id", null: false
    t.string "action", null: false
    t.string "actor", null: false
    t.string "from_status"
    t.string "to_status", null: false
    t.integer "policy_version", null: false
    t.datetime "created_at", null: false
    t.index ["notification_retention_policy_id"], name: "idx_herga_retention_events_policy"
  end

  create_table "infrastructure_notification_retention_policies", force: :cascade do |t|
    t.string "name", null: false
    t.string "reference", null: false
    t.integer "retention_days", default: 365, null: false
    t.string "status", default: "Draft", null: false
    t.integer "version", default: 1, null: false
    t.string "approved_by"
    t.datetime "approved_at"
    t.string "suspended_by"
    t.datetime "suspended_at"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["reference"], name: "idx_herga_retention_policies_reference", unique: true
    t.check_constraint "retention_days >= 30 AND retention_days <= 3650", name: "chk_herga_retention_days"
    t.check_constraint "status::text = ANY (ARRAY['Draft'::character varying, 'Approved'::character varying, 'Suspended'::character varying]::text[])", name: "chk_herga_retention_status"
    t.check_constraint "version >= 1", name: "chk_herga_retention_version"
  end

  create_table "infrastructure_notifications", force: :cascade do |t|
    t.string "event_key", null: false
    t.string "event_type", null: false
    t.string "notifiable_type"
    t.bigint "notifiable_id"
    t.string "recipient", null: false
    t.string "status", default: "Pending", null: false
    t.integer "escalation_level", default: 0, null: false
    t.integer "attempt_count", default: 0, null: false
    t.datetime "last_attempt_at"
    t.datetime "sent_at"
    t.datetime "next_attempt_at"
    t.text "last_error"
    t.string "message_id"
    t.datetime "event_occurred_at"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.string "source_type"
    t.bigint "source_id"
    t.datetime "occurred_at"
    t.datetime "attempted_at"
    t.datetime "accepted_at"
    t.datetime "policy_suppressed_at"
    t.string "policy_suppression_reason"
    t.index ["event_key"], name: "index_infrastructure_notifications_on_event_key", unique: true
    t.index ["notifiable_type", "notifiable_id"], name: "index_infrastructure_notifications_on_notifiable"
    t.index ["source_type", "source_id"], name: "idx_on_source_type_source_id_ffe64809bc"
    t.index ["status", "created_at"], name: "idx_infrastructure_notifications_status_created"
    t.index ["status", "next_attempt_at"], name: "idx_infrastructure_notifications_delivery"
  end

  create_table "infrastructure_service_discovery_runs", force: :cascade do |t|
    t.bigint "infrastructure_discovery_collector_id", null: false
    t.string "execution_identifier", null: false
    t.string "source_digest", null: false
    t.string "status", default: "Pending", null: false
    t.datetime "started_at"
    t.datetime "completed_at"
    t.integer "targets_total", default: 0, null: false
    t.integer "targets_successful", default: 0, null: false
    t.integer "targets_partial", default: 0, null: false
    t.integer "targets_failed", default: 0, null: false
    t.integer "targets_unmatched", default: 0, null: false
    t.jsonb "metadata", default: {}, null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["execution_identifier"], name: "idx_isdr_execution", unique: true
    t.index ["infrastructure_discovery_collector_id"], name: "idx_isdr_collector"
    t.index ["source_digest"], name: "idx_isdr_digest", unique: true
  end

  create_table "infrastructure_service_instances", force: :cascade do |t|
    t.bigint "infrastructure_asset_id", null: false
    t.bigint "infrastructure_service_type_id", null: false
    t.bigint "last_discovery_run_id"
    t.string "instance_key", null: false
    t.string "name", null: false
    t.string "status", default: "Unknown", null: false
    t.string "source", null: false
    t.datetime "first_observed_at"
    t.datetime "last_observed_at"
    t.jsonb "metadata", default: {}, null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["infrastructure_asset_id", "infrastructure_service_type_id", "instance_key"], name: "idx_isi_unique_identity", unique: true
    t.index ["infrastructure_asset_id"], name: "idx_isi_asset"
    t.index ["infrastructure_service_type_id"], name: "idx_isi_type"
    t.index ["last_discovery_run_id"], name: "idx_isi_last_run"
  end

  create_table "infrastructure_service_observations", force: :cascade do |t|
    t.bigint "infrastructure_service_discovery_run_id", null: false
    t.bigint "infrastructure_asset_id"
    t.string "target_hostname", null: false
    t.string "status", null: false
    t.datetime "observed_at", null: false
    t.jsonb "hardware", default: {}, null: false
    t.jsonb "operating_system", default: {}, null: false
    t.jsonb "installed_features", default: [], null: false
    t.jsonb "windows_services", default: [], null: false
    t.jsonb "diagnostics", default: [], null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["infrastructure_asset_id"], name: "idx_iso_asset"
    t.index ["infrastructure_service_discovery_run_id", "target_hostname"], name: "idx_iso_run_target", unique: true
    t.index ["infrastructure_service_discovery_run_id"], name: "idx_iso_run"
  end

  create_table "infrastructure_service_types", force: :cascade do |t|
    t.string "code", null: false
    t.string "name", null: false
    t.string "category", null: false
    t.text "description"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["code"], name: "index_infrastructure_service_types_on_code", unique: true
  end

  create_table "infrastructure_topology_observations", force: :cascade do |t|
    t.bigint "infrastructure_topology_run_id", null: false
    t.bigint "infrastructure_asset_id"
    t.string "target_hostname", null: false
    t.string "status", null: false
    t.datetime "observed_at", null: false
    t.jsonb "resources", default: [], null: false
    t.jsonb "diagnostics", default: [], null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["infrastructure_asset_id"], name: "idx_ito_asset"
    t.index ["infrastructure_topology_run_id", "target_hostname"], name: "idx_ito_target", unique: true
    t.index ["infrastructure_topology_run_id"], name: "idx_ito_run"
  end

  create_table "infrastructure_topology_resources", force: :cascade do |t|
    t.bigint "infrastructure_asset_id", null: false
    t.bigint "last_discovery_run_id", null: false
    t.string "resource_type", null: false
    t.string "resource_key", null: false
    t.string "name", null: false
    t.string "parent_key"
    t.jsonb "properties", default: {}, null: false
    t.datetime "first_observed_at", null: false
    t.datetime "last_observed_at", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["infrastructure_asset_id", "resource_type", "resource_key"], name: "idx_itres_identity", unique: true
    t.index ["infrastructure_asset_id"], name: "idx_itres_asset"
    t.index ["last_discovery_run_id"], name: "idx_itres_run"
    t.index ["resource_type"], name: "idx_itres_type"
  end

  create_table "infrastructure_topology_runs", force: :cascade do |t|
    t.bigint "infrastructure_discovery_collector_id", null: false
    t.string "execution_identifier", null: false
    t.string "source_digest", null: false
    t.string "status", null: false
    t.integer "targets_total", default: 0, null: false
    t.integer "targets_successful", default: 0, null: false
    t.integer "targets_partial", default: 0, null: false
    t.integer "targets_failed", default: 0, null: false
    t.integer "targets_unmatched", default: 0, null: false
    t.datetime "started_at"
    t.datetime "completed_at"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["execution_identifier"], name: "idx_itr_execution", unique: true
    t.index ["infrastructure_discovery_collector_id"], name: "idx_itr_collector"
    t.index ["source_digest"], name: "idx_itr_digest", unique: true
  end

  create_table "itsm_administration_events", force: :cascade do |t|
    t.bigint "actor_id", null: false
    t.string "subject_type", null: false
    t.bigint "subject_id", null: false
    t.string "action", null: false
    t.text "rationale", null: false
    t.jsonb "previous_values", default: {}, null: false
    t.jsonb "new_values", default: {}, null: false
    t.datetime "occurred_at", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["actor_id"], name: "index_itsm_administration_events_on_actor_id"
    t.index ["occurred_at"], name: "index_itsm_administration_events_on_occurred_at"
    t.index ["subject_type", "subject_id"], name: "idx_itsm_admin_subject"
    t.check_constraint "subject_id > 0", name: "chk_itsm_admin_subject_id"
    t.check_constraint "subject_type::text = ANY (ARRAY['ItsmAssignmentGroup'::character varying, 'ItsmGroupMembership'::character varying, 'ItsmSlaPolicy'::character varying]::text[])", name: "chk_itsm_admin_subject_type"
  end

  create_table "itsm_assignment_groups", force: :cascade do |t|
    t.string "code", null: false
    t.string "name", null: false
    t.text "description"
    t.bigint "manager_id"
    t.boolean "active", default: false, null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["code"], name: "index_itsm_assignment_groups_on_code", unique: true
    t.index ["manager_id"], name: "index_itsm_assignment_groups_on_manager_id"
  end

  create_table "itsm_categories", force: :cascade do |t|
    t.string "code", null: false
    t.string "name", null: false
    t.string "ticket_type", null: false
    t.bigint "parent_id"
    t.text "description"
    t.boolean "active", default: true, null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["code"], name: "index_itsm_categories_on_code", unique: true
    t.index ["parent_id"], name: "index_itsm_categories_on_parent_id"
  end

  create_table "itsm_group_memberships", force: :cascade do |t|
    t.bigint "itsm_assignment_group_id", null: false
    t.bigint "user_id", null: false
    t.string "membership_role", default: "Member", null: false
    t.boolean "active", default: true, null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["itsm_assignment_group_id", "user_id"], name: "idx_itsm_group_member", unique: true
    t.index ["itsm_assignment_group_id"], name: "index_itsm_group_memberships_on_itsm_assignment_group_id"
    t.index ["user_id"], name: "index_itsm_group_memberships_on_user_id"
  end

  create_table "itsm_incidents", force: :cascade do |t|
    t.bigint "itsm_ticket_id", null: false
    t.datetime "detected_at"
    t.datetime "service_restored_at"
    t.boolean "major_incident", default: false, null: false
    t.text "symptoms"
    t.text "workaround"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["itsm_ticket_id"], name: "index_itsm_incidents_on_itsm_ticket_id", unique: true
  end

  create_table "itsm_known_errors", force: :cascade do |t|
    t.bigint "itsm_problem_id", null: false
    t.string "title", null: false
    t.text "description", null: false
    t.text "workaround", null: false
    t.string "status", default: "Draft", null: false
    t.bigint "published_by_id"
    t.datetime "published_at"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["itsm_problem_id"], name: "index_itsm_known_errors_on_itsm_problem_id"
    t.index ["published_by_id"], name: "index_itsm_known_errors_on_published_by_id"
  end

  create_table "itsm_problems", force: :cascade do |t|
    t.bigint "itsm_ticket_id", null: false
    t.text "root_cause"
    t.text "workaround"
    t.text "permanent_resolution"
    t.datetime "root_cause_identified_at"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["itsm_ticket_id"], name: "index_itsm_problems_on_itsm_ticket_id", unique: true
  end

  create_table "itsm_service_catalogue_items", force: :cascade do |t|
    t.string "code", null: false
    t.string "name", null: false
    t.text "description", null: false
    t.string "status", default: "Draft", null: false
    t.boolean "approval_required", default: true, null: false
    t.bigint "cmdb_business_service_id"
    t.bigint "itsm_assignment_group_id"
    t.jsonb "request_schema", default: {}, null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["cmdb_business_service_id"], name: "index_itsm_service_catalogue_items_on_cmdb_business_service_id"
    t.index ["code"], name: "index_itsm_service_catalogue_items_on_code", unique: true
    t.index ["itsm_assignment_group_id"], name: "index_itsm_service_catalogue_items_on_itsm_assignment_group_id"
  end

  create_table "itsm_service_requests", force: :cascade do |t|
    t.bigint "itsm_ticket_id", null: false
    t.bigint "itsm_service_catalogue_item_id"
    t.string "approval_status", default: "NotRequested", null: false
    t.jsonb "request_parameters", default: {}, null: false
    t.text "fulfilment_summary"
    t.datetime "fulfilled_at"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["itsm_service_catalogue_item_id"], name: "index_itsm_service_requests_on_itsm_service_catalogue_item_id"
    t.index ["itsm_ticket_id"], name: "index_itsm_service_requests_on_itsm_ticket_id", unique: true
  end

  create_table "itsm_sla_measurements", force: :cascade do |t|
    t.bigint "itsm_ticket_id", null: false
    t.bigint "itsm_sla_policy_id", null: false
    t.string "metric", null: false
    t.string "status", default: "Running", null: false
    t.datetime "started_at", null: false
    t.datetime "due_at", null: false
    t.datetime "completed_at"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["itsm_sla_policy_id"], name: "index_itsm_sla_measurements_on_itsm_sla_policy_id"
    t.index ["itsm_ticket_id", "itsm_sla_policy_id", "metric"], name: "idx_itsm_sla_measurement", unique: true
    t.index ["itsm_ticket_id"], name: "index_itsm_sla_measurements_on_itsm_ticket_id"
    t.check_constraint "due_at >= started_at", name: "chk_itsm_sla_due"
  end

  create_table "itsm_sla_policies", force: :cascade do |t|
    t.string "code", null: false
    t.string "name", null: false
    t.string "ticket_type", null: false
    t.string "priority", null: false
    t.integer "response_minutes", null: false
    t.integer "resolution_minutes", null: false
    t.boolean "active", default: false, null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["code"], name: "index_itsm_sla_policies_on_code", unique: true
    t.index ["ticket_type", "priority"], name: "idx_itsm_unique_active_sla", unique: true, where: "(active = true)"
    t.check_constraint "response_minutes > 0 AND resolution_minutes >= response_minutes", name: "chk_itsm_sla_targets"
  end

  create_table "itsm_ticket_assignments", force: :cascade do |t|
    t.bigint "itsm_ticket_id", null: false
    t.bigint "itsm_assignment_group_id", null: false
    t.bigint "assigned_to_id"
    t.bigint "assigned_by_id", null: false
    t.datetime "assigned_at", null: false
    t.datetime "ended_at"
    t.text "reason", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["assigned_by_id"], name: "index_itsm_ticket_assignments_on_assigned_by_id"
    t.index ["assigned_to_id"], name: "index_itsm_ticket_assignments_on_assigned_to_id"
    t.index ["itsm_assignment_group_id"], name: "index_itsm_ticket_assignments_on_itsm_assignment_group_id"
    t.index ["itsm_ticket_id"], name: "idx_itsm_current_assignment", unique: true, where: "(ended_at IS NULL)"
    t.index ["itsm_ticket_id"], name: "index_itsm_ticket_assignments_on_itsm_ticket_id"
    t.check_constraint "ended_at IS NULL OR ended_at >= assigned_at", name: "chk_itsm_assignment_period"
  end

  create_table "itsm_ticket_cis", force: :cascade do |t|
    t.bigint "itsm_ticket_id", null: false
    t.bigint "cmdb_configuration_item_id", null: false
    t.string "relationship_type", default: "Related", null: false
    t.text "description"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["cmdb_configuration_item_id"], name: "index_itsm_ticket_cis_on_cmdb_configuration_item_id"
    t.index ["itsm_ticket_id", "cmdb_configuration_item_id"], name: "idx_itsm_ticket_ci", unique: true
    t.index ["itsm_ticket_id"], name: "index_itsm_ticket_cis_on_itsm_ticket_id"
  end

  create_table "itsm_ticket_comments", force: :cascade do |t|
    t.bigint "itsm_ticket_id", null: false
    t.bigint "author_id", null: false
    t.text "body", null: false
    t.string "visibility", default: "Internal", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["author_id"], name: "index_itsm_ticket_comments_on_author_id"
    t.index ["itsm_ticket_id"], name: "index_itsm_ticket_comments_on_itsm_ticket_id"
    t.check_constraint "visibility::text = ANY (ARRAY['Public'::character varying, 'Internal'::character varying]::text[])", name: "chk_itsm_comment_visibility"
  end

  create_table "itsm_ticket_events", force: :cascade do |t|
    t.bigint "itsm_ticket_id", null: false
    t.bigint "actor_id", null: false
    t.string "event_type", null: false
    t.text "description", null: false
    t.datetime "occurred_at", null: false
    t.jsonb "previous_values", default: {}, null: false
    t.jsonb "new_values", default: {}, null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["actor_id"], name: "index_itsm_ticket_events_on_actor_id"
    t.index ["itsm_ticket_id"], name: "index_itsm_ticket_events_on_itsm_ticket_id"
    t.index ["occurred_at"], name: "index_itsm_ticket_events_on_occurred_at"
  end

  create_table "itsm_ticket_relationships", force: :cascade do |t|
    t.bigint "source_ticket_id", null: false
    t.bigint "target_ticket_id", null: false
    t.bigint "created_by_id", null: false
    t.string "relationship_type", null: false
    t.text "description"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["created_by_id"], name: "index_itsm_ticket_relationships_on_created_by_id"
    t.index ["source_ticket_id", "target_ticket_id", "relationship_type"], name: "idx_itsm_ticket_relationship", unique: true
    t.index ["source_ticket_id"], name: "index_itsm_ticket_relationships_on_source_ticket_id"
    t.index ["target_ticket_id"], name: "index_itsm_ticket_relationships_on_target_ticket_id"
    t.check_constraint "source_ticket_id <> target_ticket_id", name: "chk_itsm_relationship_not_self"
  end

  create_table "itsm_tickets", force: :cascade do |t|
    t.string "ticket_number", null: false
    t.string "ticket_type", null: false
    t.string "short_description", limit: 200, null: false
    t.text "description", null: false
    t.string "status", default: "New", null: false
    t.string "impact", default: "Medium", null: false
    t.string "urgency", default: "Medium", null: false
    t.string "priority", default: "P3", null: false
    t.bigint "requested_by_id", null: false
    t.bigint "opened_by_id", null: false
    t.bigint "assigned_to_id"
    t.bigint "itsm_category_id"
    t.bigint "itsm_assignment_group_id"
    t.bigint "cmdb_business_service_id"
    t.datetime "opened_at", null: false
    t.datetime "first_response_at"
    t.datetime "resolved_at"
    t.datetime "closed_at"
    t.text "resolution_summary"
    t.integer "lock_version", default: 0, null: false
    t.jsonb "metadata", default: {}, null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["assigned_to_id"], name: "index_itsm_tickets_on_assigned_to_id"
    t.index ["cmdb_business_service_id"], name: "index_itsm_tickets_on_cmdb_business_service_id"
    t.index ["itsm_assignment_group_id"], name: "index_itsm_tickets_on_itsm_assignment_group_id"
    t.index ["itsm_category_id"], name: "index_itsm_tickets_on_itsm_category_id"
    t.index ["opened_at"], name: "index_itsm_tickets_on_opened_at"
    t.index ["opened_by_id"], name: "index_itsm_tickets_on_opened_by_id"
    t.index ["requested_by_id"], name: "index_itsm_tickets_on_requested_by_id"
    t.index ["status", "priority"], name: "index_itsm_tickets_on_status_and_priority"
    t.index ["ticket_number"], name: "index_itsm_tickets_on_ticket_number", unique: true
    t.index ["ticket_type", "status"], name: "index_itsm_tickets_on_ticket_type_and_status"
    t.check_constraint "(impact::text = ANY (ARRAY['High'::character varying, 'Medium'::character varying, 'Low'::character varying]::text[])) AND (urgency::text = ANY (ARRAY['High'::character varying, 'Medium'::character varying, 'Low'::character varying]::text[]))", name: "chk_itsm_ticket_severity"
    t.check_constraint "priority::text = ANY (ARRAY['P1'::character varying, 'P2'::character varying, 'P3'::character varying, 'P4'::character varying, 'P5'::character varying]::text[])", name: "chk_itsm_ticket_priority"
    t.check_constraint "status::text = ANY (ARRAY['New'::character varying, 'Assigned'::character varying, 'InProgress'::character varying, 'Pending'::character varying, 'Resolved'::character varying, 'Closed'::character varying, 'Cancelled'::character varying]::text[])", name: "chk_itsm_ticket_status"
    t.check_constraint "ticket_type::text = ANY (ARRAY['Incident'::character varying, 'ServiceRequest'::character varying, 'Problem'::character varying]::text[])", name: "chk_itsm_ticket_type"
  end

  create_table "portal_applications", force: :cascade do |t|
    t.string "name"
    t.text "description"
    t.string "url"
    t.string "category"
    t.string "icon"
    t.boolean "active", default: true, null: false
    t.integer "position", default: 0, null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
  end

  create_table "users", force: :cascade do |t|
    t.string "username", null: false
    t.string "email"
    t.string "display_name"
    t.text "ad_dn"
    t.boolean "admin", default: false, null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["username"], name: "index_users_on_username", unique: true
  end

  add_foreign_key "change_approval_decisions", "change_requests"
  add_foreign_key "change_approval_decisions", "change_risk_assessments"
  add_foreign_key "change_approval_decisions", "users", column: "decided_by_id"
  add_foreign_key "change_cab_memberships", "users"
  add_foreign_key "change_cab_memberships", "users", column: "configured_by_id"
  add_foreign_key "change_configuration_items", "change_requests"
  add_foreign_key "change_configuration_items", "cmdb_configuration_items"
  add_foreign_key "change_events", "change_requests"
  add_foreign_key "change_events", "users", column: "actor_id"
  add_foreign_key "change_implementation_records", "change_requests"
  add_foreign_key "change_implementation_records", "users", column: "actor_id"
  add_foreign_key "change_maintenance_windows", "users", column: "configured_by_id"
  add_foreign_key "change_plans", "change_requests"
  add_foreign_key "change_requests", "change_maintenance_windows"
  add_foreign_key "change_requests", "cmdb_business_services"
  add_foreign_key "change_requests", "users", column: "approved_by_id"
  add_foreign_key "change_requests", "users", column: "requested_by_id"
  add_foreign_key "change_risk_assessments", "change_requests"
  add_foreign_key "change_risk_assessments", "users", column: "assessed_by_id"
  add_foreign_key "change_ticket_links", "change_requests"
  add_foreign_key "change_ticket_links", "itsm_tickets"
  add_foreign_key "cmdb_configuration_items", "cmdb_ci_types"
  add_foreign_key "cmdb_governance_events", "users", column: "actor_id"
  add_foreign_key "cmdb_lifecycle_events", "cmdb_configuration_items"
  add_foreign_key "cmdb_lifecycle_events", "users", column: "actor_id"
  add_foreign_key "cmdb_reconciliation_events", "cmdb_configuration_items"
  add_foreign_key "cmdb_reconciliation_events", "cmdb_reconciliation_runs"
  add_foreign_key "cmdb_reconciliation_runs", "users", column: "initiated_by_id"
  add_foreign_key "cmdb_relationships", "cmdb_configuration_items", column: "source_ci_id"
  add_foreign_key "cmdb_relationships", "cmdb_configuration_items", column: "target_ci_id"
  add_foreign_key "cmdb_relationships", "cmdb_relationship_types"
  add_foreign_key "cmdb_resource_collector_scopes", "cmdb_configuration_items"
  add_foreign_key "cmdb_resource_collector_scopes", "cmdb_source_references"
  add_foreign_key "cmdb_resource_collector_scopes", "enterprise_collector_targets"
  add_foreign_key "cmdb_resource_collector_scopes", "users", column: "approved_by_id"
  add_foreign_key "cmdb_resource_collector_scopes", "users", column: "registered_by_id"
  add_foreign_key "cmdb_resource_evidence_executions", "enterprise_monitoring_collectors"
  add_foreign_key "cmdb_resource_evidence_executions", "enterprise_monitoring_targets"
  add_foreign_key "cmdb_resource_evidence_executions", "users", column: "submitted_by_id"
  add_foreign_key "cmdb_resource_evidence_observations", "cmdb_configuration_items"
  add_foreign_key "cmdb_resource_evidence_observations", "cmdb_resource_collector_scopes"
  add_foreign_key "cmdb_resource_evidence_observations", "cmdb_resource_evidence_executions"
  add_foreign_key "cmdb_resource_evidence_observations", "cmdb_source_references"
  add_foreign_key "cmdb_service_dependencies", "cmdb_business_services"
  add_foreign_key "cmdb_service_dependencies", "cmdb_configuration_items"
  add_foreign_key "cmdb_source_references", "cmdb_configuration_items"
  add_foreign_key "cmdb_source_references", "cmdb_reconciliation_runs", column: "last_reconciliation_run_id"
  add_foreign_key "corporate_announcement_events", "corporate_announcements"
  add_foreign_key "corporate_announcement_events", "users", column: "actor_id"
  add_foreign_key "corporate_announcement_receipts", "corporate_announcements"
  add_foreign_key "corporate_announcement_receipts", "users"
  add_foreign_key "cyber_assessment_events", "cyber_assessment_runs"
  add_foreign_key "cyber_assessment_events", "cyber_scanners"
  add_foreign_key "cyber_assessment_events", "users", column: "actor_id"
  add_foreign_key "cyber_assessment_runs", "cyber_scanners"
  add_foreign_key "cyber_assessment_runs", "users", column: "imported_by_id"
  add_foreign_key "cyber_compliance_events", "cyber_compliance_results"
  add_foreign_key "cyber_compliance_events", "cyber_findings"
  add_foreign_key "cyber_compliance_events", "cyber_security_baselines"
  add_foreign_key "cyber_compliance_events", "users", column: "actor_id"
  add_foreign_key "cyber_compliance_results", "cmdb_configuration_items"
  add_foreign_key "cyber_compliance_results", "cyber_compliance_rules"
  add_foreign_key "cyber_compliance_results", "cyber_compliance_runs"
  add_foreign_key "cyber_compliance_results", "infrastructure_configuration_resources"
  add_foreign_key "cyber_compliance_results", "infrastructure_configuration_runs"
  add_foreign_key "cyber_compliance_rules", "cyber_security_baselines"
  add_foreign_key "cyber_compliance_runs", "cyber_security_baselines"
  add_foreign_key "cyber_compliance_runs", "users", column: "assessed_by_id"
  add_foreign_key "cyber_finding_events", "cyber_findings"
  add_foreign_key "cyber_finding_events", "users", column: "actor_id"
  add_foreign_key "cyber_finding_links", "cyber_findings"
  add_foreign_key "cyber_finding_links", "users", column: "linked_by_id"
  add_foreign_key "cyber_findings", "cmdb_configuration_items"
  add_foreign_key "cyber_findings", "cyber_vulnerabilities"
  add_foreign_key "cyber_findings", "users", column: "closed_by_id"
  add_foreign_key "cyber_findings", "users", column: "owner_id"
  add_foreign_key "cyber_findings", "users", column: "registered_by_id"
  add_foreign_key "cyber_findings", "users", column: "remediation_submitted_by_id"
  add_foreign_key "cyber_incident_events", "cyber_incidents"
  add_foreign_key "cyber_incident_events", "users", column: "actor_id"
  add_foreign_key "cyber_incident_evidences", "cyber_incidents"
  add_foreign_key "cyber_incident_evidences", "users", column: "recorded_by_id"
  add_foreign_key "cyber_incident_links", "cyber_incidents"
  add_foreign_key "cyber_incident_links", "users", column: "linked_by_id"
  add_foreign_key "cyber_incidents", "users", column: "closed_by_id"
  add_foreign_key "cyber_incidents", "users", column: "owner_id"
  add_foreign_key "cyber_incidents", "users", column: "registered_by_id"
  add_foreign_key "cyber_observation_resolutions", "cmdb_configuration_items"
  add_foreign_key "cyber_observation_resolutions", "cyber_findings"
  add_foreign_key "cyber_observation_resolutions", "cyber_security_observations"
  add_foreign_key "cyber_observation_resolutions", "users", column: "resolved_by_id"
  add_foreign_key "cyber_patch_campaigns", "users", column: "approved_by_id"
  add_foreign_key "cyber_patch_campaigns", "users", column: "closed_by_id"
  add_foreign_key "cyber_patch_campaigns", "users", column: "owner_id"
  add_foreign_key "cyber_patch_campaigns", "users", column: "registered_by_id"
  add_foreign_key "cyber_patch_events", "cyber_patch_campaigns"
  add_foreign_key "cyber_patch_events", "cyber_patch_exposures"
  add_foreign_key "cyber_patch_events", "cyber_patches"
  add_foreign_key "cyber_patch_events", "users", column: "actor_id"
  add_foreign_key "cyber_patch_exceptions", "cyber_patch_exposures"
  add_foreign_key "cyber_patch_exceptions", "users", column: "approved_by_id"
  add_foreign_key "cyber_patch_exceptions", "users", column: "requested_by_id"
  add_foreign_key "cyber_patch_exposures", "change_requests"
  add_foreign_key "cyber_patch_exposures", "cmdb_configuration_items"
  add_foreign_key "cyber_patch_exposures", "cyber_findings"
  add_foreign_key "cyber_patch_exposures", "cyber_patch_campaigns"
  add_foreign_key "cyber_patch_exposures", "cyber_patches"
  add_foreign_key "cyber_patch_exposures", "users", column: "deployed_by_id"
  add_foreign_key "cyber_patch_exposures", "users", column: "owner_id"
  add_foreign_key "cyber_patch_exposures", "users", column: "registered_by_id"
  add_foreign_key "cyber_patch_exposures", "users", column: "verified_by_id"
  add_foreign_key "cyber_patch_verifications", "cyber_patch_exposures"
  add_foreign_key "cyber_patch_verifications", "users", column: "verified_by_id"
  add_foreign_key "cyber_patches", "users", column: "registered_by_id"
  add_foreign_key "cyber_risk_exceptions", "cyber_findings"
  add_foreign_key "cyber_risk_exceptions", "users", column: "approved_by_id"
  add_foreign_key "cyber_risk_exceptions", "users", column: "requested_by_id"
  add_foreign_key "cyber_scan_targets", "cmdb_configuration_items"
  add_foreign_key "cyber_scan_targets", "cyber_scanners"
  add_foreign_key "cyber_scan_targets", "users", column: "authorised_by_id"
  add_foreign_key "cyber_scanners", "users", column: "registered_by_id"
  add_foreign_key "cyber_security_baselines", "users", column: "approved_by_id"
  add_foreign_key "cyber_security_baselines", "users", column: "registered_by_id"
  add_foreign_key "cyber_security_observations", "cyber_assessment_runs"
  add_foreign_key "cyber_verifications", "cyber_findings"
  add_foreign_key "cyber_verifications", "users", column: "verified_by_id"
  add_foreign_key "directory_configuration_audits", "directory_domains"
  add_foreign_key "directory_configuration_audits", "directory_forests"
  add_foreign_key "directory_discovery_events", "directory_discovery_runs"
  add_foreign_key "directory_discovery_events", "directory_domains"
  add_foreign_key "directory_discovery_runs", "directory_domains"
  add_foreign_key "directory_discovery_runs", "directory_forests"
  add_foreign_key "directory_discovery_runs", "users", column: "initiated_by_id"
  add_foreign_key "directory_domain_controllers", "directory_domains"
  add_foreign_key "directory_domain_controllers", "directory_sites"
  add_foreign_key "directory_domain_controllers", "infrastructure_assets"
  add_foreign_key "directory_domains", "directory_domains", column: "parent_domain_id"
  add_foreign_key "directory_domains", "directory_forests"
  add_foreign_key "directory_group_memberships", "directory_discovery_runs"
  add_foreign_key "directory_group_memberships", "directory_domains", column: "member_directory_domain_id"
  add_foreign_key "directory_group_memberships", "directory_groups"
  add_foreign_key "directory_group_memberships", "directory_groups", column: "member_directory_group_id"
  add_foreign_key "directory_group_memberships", "directory_users", column: "member_directory_user_id"
  add_foreign_key "directory_groups", "directory_discovery_runs"
  add_foreign_key "directory_groups", "directory_domains"
  add_foreign_key "directory_sites", "directory_forests"
  add_foreign_key "directory_subnets", "directory_forests"
  add_foreign_key "directory_subnets", "directory_sites"
  add_foreign_key "directory_trusts", "directory_domains", column: "source_domain_id"
  add_foreign_key "directory_trusts", "directory_domains", column: "target_domain_id"
  add_foreign_key "directory_users", "directory_discovery_runs"
  add_foreign_key "directory_users", "directory_domains"
  add_foreign_key "enterprise_alert_rules", "enterprise_monitoring_targets"
  add_foreign_key "enterprise_alert_rules", "users", column: "approved_by_id"
  add_foreign_key "enterprise_alert_rules", "users", column: "registered_by_id"
  add_foreign_key "enterprise_collection_executions", "enterprise_monitoring_collectors"
  add_foreign_key "enterprise_collection_executions", "enterprise_monitoring_targets"
  add_foreign_key "enterprise_collection_executions", "users", column: "submitted_by_id"
  add_foreign_key "enterprise_collector_targets", "enterprise_monitoring_collectors"
  add_foreign_key "enterprise_collector_targets", "enterprise_monitoring_targets"
  add_foreign_key "enterprise_collector_targets", "users", column: "authorised_by_id"
  add_foreign_key "enterprise_escalation_events", "enterprise_escalation_policies"
  add_foreign_key "enterprise_escalation_events", "enterprise_escalation_records"
  add_foreign_key "enterprise_escalation_events", "users", column: "actor_id"
  add_foreign_key "enterprise_escalation_policies", "users", column: "approved_by_id"
  add_foreign_key "enterprise_escalation_policies", "users", column: "registered_by_id"
  add_foreign_key "enterprise_escalation_records", "cmdb_configuration_items"
  add_foreign_key "enterprise_escalation_records", "enterprise_escalation_policies"
  add_foreign_key "enterprise_escalation_records", "enterprise_monitoring_alerts"
  add_foreign_key "enterprise_escalation_records", "itsm_tickets"
  add_foreign_key "enterprise_escalation_records", "users", column: "registered_by_id"
  add_foreign_key "enterprise_governance_closures", "change_requests"
  add_foreign_key "enterprise_governance_closures", "enterprise_implementation_reviews"
  add_foreign_key "enterprise_governance_closures", "enterprise_releases"
  add_foreign_key "enterprise_governance_closures", "users", column: "closed_by_id"
  add_foreign_key "enterprise_implementation_reviews", "change_requests"
  add_foreign_key "enterprise_implementation_reviews", "enterprise_releases"
  add_foreign_key "enterprise_implementation_reviews", "users", column: "reviewed_by_id"
  add_foreign_key "enterprise_monitoring_alerts", "enterprise_alert_rules"
  add_foreign_key "enterprise_monitoring_alerts", "users", column: "acknowledged_by_id"
  add_foreign_key "enterprise_monitoring_collectors", "users", column: "approved_by_id"
  add_foreign_key "enterprise_monitoring_collectors", "users", column: "registered_by_id"
  add_foreign_key "enterprise_monitoring_events", "enterprise_monitoring_profiles"
  add_foreign_key "enterprise_monitoring_events", "enterprise_monitoring_targets"
  add_foreign_key "enterprise_monitoring_events", "users", column: "actor_id"
  add_foreign_key "enterprise_monitoring_observations", "enterprise_monitoring_targets"
  add_foreign_key "enterprise_monitoring_profiles", "users", column: "approved_by_id"
  add_foreign_key "enterprise_monitoring_profiles", "users", column: "registered_by_id"
  add_foreign_key "enterprise_monitoring_targets", "cmdb_configuration_items"
  add_foreign_key "enterprise_monitoring_targets", "enterprise_monitoring_profiles"
  add_foreign_key "enterprise_monitoring_targets", "users", column: "authorised_by_id"
  add_foreign_key "enterprise_operational_events", "enterprise_collection_executions"
  add_foreign_key "enterprise_operational_events", "enterprise_monitoring_targets"
  add_foreign_key "enterprise_release_changes", "change_requests"
  add_foreign_key "enterprise_release_changes", "enterprise_releases"
  add_foreign_key "enterprise_release_changes", "users", column: "linked_by_id"
  add_foreign_key "enterprise_release_events", "enterprise_releases"
  add_foreign_key "enterprise_release_events", "users", column: "actor_id"
  add_foreign_key "enterprise_releases", "users", column: "owner_id"
  add_foreign_key "enterprise_telemetry_samples", "enterprise_monitoring_targets"
  add_foreign_key "enterprise_telemetry_samples", "users", column: "imported_by_id"
  add_foreign_key "grc_assurance_events", "grc_controls"
  add_foreign_key "grc_assurance_events", "grc_findings"
  add_foreign_key "grc_assurance_events", "users", column: "actor_id"
  add_foreign_key "grc_assurance_reviews", "grc_control_tests"
  add_foreign_key "grc_assurance_reviews", "users", column: "reviewed_by_id"
  add_foreign_key "grc_control_assessments", "grc_controls"
  add_foreign_key "grc_control_assessments", "users", column: "assessed_by_id"
  add_foreign_key "grc_control_events", "grc_controls"
  add_foreign_key "grc_control_events", "users", column: "actor_id"
  add_foreign_key "grc_control_test_plans", "grc_controls"
  add_foreign_key "grc_control_test_plans", "users", column: "approved_by_id"
  add_foreign_key "grc_control_test_plans", "users", column: "created_by_id"
  add_foreign_key "grc_control_test_plans", "users", column: "tester_id"
  add_foreign_key "grc_control_tests", "grc_control_test_plans"
  add_foreign_key "grc_control_tests", "users", column: "performed_by_id"
  add_foreign_key "grc_controls", "users", column: "approved_by_id"
  add_foreign_key "grc_controls", "users", column: "owner_id"
  add_foreign_key "grc_controls", "users", column: "registered_by_id"
  add_foreign_key "grc_findings", "grc_control_tests"
  add_foreign_key "grc_findings", "grc_control_tests", column: "retest_id"
  add_foreign_key "grc_findings", "grc_controls"
  add_foreign_key "grc_findings", "users", column: "closed_by_id"
  add_foreign_key "grc_findings", "users", column: "owner_id"
  add_foreign_key "grc_findings", "users", column: "raised_by_id"
  add_foreign_key "grc_remediation_actions", "grc_findings"
  add_foreign_key "grc_remediation_actions", "users", column: "assigned_to_id"
  add_foreign_key "grc_remediation_actions", "users", column: "created_by_id"
  add_foreign_key "grc_risk_acceptances", "grc_risk_assessments"
  add_foreign_key "grc_risk_acceptances", "grc_risk_authorities"
  add_foreign_key "grc_risk_acceptances", "grc_risks"
  add_foreign_key "grc_risk_acceptances", "users", column: "decided_by_id"
  add_foreign_key "grc_risk_appetites", "grc_risk_categories"
  add_foreign_key "grc_risk_appetites", "users", column: "approved_by_id"
  add_foreign_key "grc_risk_assessments", "grc_risks"
  add_foreign_key "grc_risk_assessments", "users", column: "assessed_by_id"
  add_foreign_key "grc_risk_authorities", "users"
  add_foreign_key "grc_risk_authorities", "users", column: "configured_by_id"
  add_foreign_key "grc_risk_business_services", "cmdb_business_services"
  add_foreign_key "grc_risk_business_services", "grc_risks"
  add_foreign_key "grc_risk_changes", "change_requests"
  add_foreign_key "grc_risk_changes", "grc_risks"
  add_foreign_key "grc_risk_configuration_items", "cmdb_configuration_items"
  add_foreign_key "grc_risk_configuration_items", "grc_risks"
  add_foreign_key "grc_risk_controls", "grc_controls"
  add_foreign_key "grc_risk_controls", "grc_risks"
  add_foreign_key "grc_risk_controls", "users", column: "approved_by_id"
  add_foreign_key "grc_risk_controls", "users", column: "mapped_by_id"
  add_foreign_key "grc_risk_events", "grc_risks"
  add_foreign_key "grc_risk_events", "users", column: "actor_id"
  add_foreign_key "grc_risk_tickets", "grc_risks"
  add_foreign_key "grc_risk_tickets", "itsm_tickets"
  add_foreign_key "grc_risk_treatments", "grc_risks"
  add_foreign_key "grc_risk_treatments", "users", column: "assigned_to_id"
  add_foreign_key "grc_risks", "grc_risk_categories"
  add_foreign_key "grc_risks", "users", column: "owner_id"
  add_foreign_key "grc_risks", "users", column: "registered_by_id"
  add_foreign_key "infrastructure_assets", "directory_discovery_runs"
  add_foreign_key "infrastructure_assets", "directory_domains", on_delete: :restrict
  add_foreign_key "infrastructure_assets", "directory_sites", on_delete: :restrict
  add_foreign_key "infrastructure_assets", "directory_subnets", on_delete: :restrict
  add_foreign_key "infrastructure_availability_alerts", "infrastructure_assets"
  add_foreign_key "infrastructure_availability_alerts", "users", column: "acknowledged_by_id"
  add_foreign_key "infrastructure_availability_assessments", "infrastructure_assets"
  add_foreign_key "infrastructure_availability_policy_changes", "infrastructure_assets"
  add_foreign_key "infrastructure_availability_policy_changes", "users"
  add_foreign_key "infrastructure_configuration_observations", "infrastructure_assets"
  add_foreign_key "infrastructure_configuration_observations", "infrastructure_configuration_runs"
  add_foreign_key "infrastructure_configuration_resources", "infrastructure_assets"
  add_foreign_key "infrastructure_configuration_resources", "infrastructure_configuration_runs", column: "last_discovery_run_id"
  add_foreign_key "infrastructure_configuration_runs", "infrastructure_discovery_collectors"
  add_foreign_key "infrastructure_connectivity_results", "infrastructure_assets"
  add_foreign_key "infrastructure_connectivity_results", "infrastructure_monitoring_runs"
  add_foreign_key "infrastructure_discovery_targets", "infrastructure_assets"
  add_foreign_key "infrastructure_incident_events", "infrastructure_incidents"
  add_foreign_key "infrastructure_incident_events", "users"
  add_foreign_key "infrastructure_incidents", "infrastructure_assets"
  add_foreign_key "infrastructure_incidents", "users", column: "acknowledged_by_id"
  add_foreign_key "infrastructure_incidents", "users", column: "assigned_to_id"
  add_foreign_key "infrastructure_incidents", "users", column: "resolved_by_id"
  add_foreign_key "infrastructure_notification_attempts", "infrastructure_notifications"
  add_foreign_key "infrastructure_notification_legal_hold_events", "infrastructure_notification_legal_holds", column: "notification_legal_hold_id"
  add_foreign_key "infrastructure_notification_legal_holds", "infrastructure_notifications"
  add_foreign_key "infrastructure_notification_retention_events", "infrastructure_notification_retention_policies", column: "notification_retention_policy_id"
  add_foreign_key "infrastructure_service_discovery_runs", "infrastructure_discovery_collectors"
  add_foreign_key "infrastructure_service_instances", "infrastructure_assets"
  add_foreign_key "infrastructure_service_instances", "infrastructure_service_discovery_runs", column: "last_discovery_run_id"
  add_foreign_key "infrastructure_service_instances", "infrastructure_service_types"
  add_foreign_key "infrastructure_service_observations", "infrastructure_assets"
  add_foreign_key "infrastructure_service_observations", "infrastructure_service_discovery_runs"
  add_foreign_key "infrastructure_topology_observations", "infrastructure_assets"
  add_foreign_key "infrastructure_topology_observations", "infrastructure_topology_runs"
  add_foreign_key "infrastructure_topology_resources", "infrastructure_assets"
  add_foreign_key "infrastructure_topology_resources", "infrastructure_topology_runs", column: "last_discovery_run_id"
  add_foreign_key "infrastructure_topology_runs", "infrastructure_discovery_collectors"
  add_foreign_key "itsm_administration_events", "users", column: "actor_id"
  add_foreign_key "itsm_assignment_groups", "users", column: "manager_id"
  add_foreign_key "itsm_categories", "itsm_categories", column: "parent_id"
  add_foreign_key "itsm_group_memberships", "itsm_assignment_groups"
  add_foreign_key "itsm_group_memberships", "users"
  add_foreign_key "itsm_incidents", "itsm_tickets"
  add_foreign_key "itsm_known_errors", "itsm_problems"
  add_foreign_key "itsm_known_errors", "users", column: "published_by_id"
  add_foreign_key "itsm_problems", "itsm_tickets"
  add_foreign_key "itsm_service_catalogue_items", "cmdb_business_services"
  add_foreign_key "itsm_service_catalogue_items", "itsm_assignment_groups"
  add_foreign_key "itsm_service_requests", "itsm_service_catalogue_items"
  add_foreign_key "itsm_service_requests", "itsm_tickets"
  add_foreign_key "itsm_sla_measurements", "itsm_sla_policies"
  add_foreign_key "itsm_sla_measurements", "itsm_tickets"
  add_foreign_key "itsm_ticket_assignments", "itsm_assignment_groups"
  add_foreign_key "itsm_ticket_assignments", "itsm_tickets"
  add_foreign_key "itsm_ticket_assignments", "users", column: "assigned_by_id"
  add_foreign_key "itsm_ticket_assignments", "users", column: "assigned_to_id"
  add_foreign_key "itsm_ticket_cis", "cmdb_configuration_items"
  add_foreign_key "itsm_ticket_cis", "itsm_tickets"
  add_foreign_key "itsm_ticket_comments", "itsm_tickets"
  add_foreign_key "itsm_ticket_comments", "users", column: "author_id"
  add_foreign_key "itsm_ticket_events", "itsm_tickets"
  add_foreign_key "itsm_ticket_events", "users", column: "actor_id"
  add_foreign_key "itsm_ticket_relationships", "itsm_tickets", column: "source_ticket_id"
  add_foreign_key "itsm_ticket_relationships", "itsm_tickets", column: "target_ticket_id"
  add_foreign_key "itsm_ticket_relationships", "users", column: "created_by_id"
  add_foreign_key "itsm_tickets", "cmdb_business_services"
  add_foreign_key "itsm_tickets", "itsm_assignment_groups"
  add_foreign_key "itsm_tickets", "itsm_categories"
  add_foreign_key "itsm_tickets", "users", column: "assigned_to_id"
  add_foreign_key "itsm_tickets", "users", column: "opened_by_id"
  add_foreign_key "itsm_tickets", "users", column: "requested_by_id"
end
