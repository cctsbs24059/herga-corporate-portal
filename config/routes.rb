# frozen_string_literal: true

# ============================================================
# HERGA CORPORATE PORTAL
# Application Routing Configuration
# ============================================================

Rails.application.routes.draw do

  # ==========================================================
  # STAGE 6 - ENTERPRISE CONFIGURATION MANAGEMENT
  # ==========================================================

  get "enterprise_cmdb",
      to: "enterprise_cmdb#index",
      as: :enterprise_cmdb

  get "enterprise_cmdb/items",
      to: "enterprise_cmdb#items",
      as: :enterprise_cmdb_items

  get "enterprise_cmdb/register",
      to: "enterprise_cmdb#register",
      as: :enterprise_cmdb_register

  get "enterprise_cmdb/items/:id",
      to: "enterprise_cmdb#item",
      as: :enterprise_cmdb_item,
      constraints: { id: /[1-9][0-9]*/ }

  get "enterprise_cmdb/items/:id/graph",
      to: "enterprise_cmdb#graph",
      as: :enterprise_cmdb_graph,
      constraints: { id: /[1-9][0-9]*/ }

  get "enterprise_cmdb/items/:id/impact",
      to: "enterprise_cmdb#impact",
      as: :enterprise_cmdb_impact,
      constraints: { id: /[1-9][0-9]*/ }

  get "enterprise_cmdb/services",
      to: "enterprise_cmdb#services",
      as: :enterprise_cmdb_services

  get "enterprise_cmdb/services/:id",
      to: "enterprise_cmdb#service",
      as: :enterprise_cmdb_service,
      constraints: { id: /[1-9][0-9]*/ }

  get "enterprise_cmdb/relationships",
      to: "enterprise_cmdb#relationships",
      as: :enterprise_cmdb_relationships

  get "enterprise_cmdb/reconciliation",
      to: "enterprise_cmdb#reconciliation",
      as: :enterprise_cmdb_reconciliation

  get "enterprise_cmdb/audit",
      to: "enterprise_cmdb#audit",
      as: :enterprise_cmdb_audit

  post "enterprise_cmdb/governance/register",
       to: "cmdb_governance#register",
       as: :cmdb_governance_register

  patch "enterprise_cmdb/governance/items/:id",
        to: "cmdb_governance#update_item",
        as: :cmdb_governance_update_item,
        constraints: { id: /[1-9][0-9]*/ }

  patch "enterprise_cmdb/governance/items/:id/lifecycle",
        to: "cmdb_governance#transition_item",
        as: :cmdb_governance_transition_item,
        constraints: { id: /[1-9][0-9]*/ }

  patch "enterprise_cmdb/governance/items/:id/classification",
        to: "cmdb_governance#reclassify_item",
        as: :cmdb_governance_reclassify_item,
        constraints: { id: /[1-9][0-9]*/ }

  patch "enterprise_cmdb/governance/services/:id",
        to: "cmdb_governance#update_service",
        as: :cmdb_governance_update_service,
        constraints: { id: /[1-9][0-9]*/ }

  patch "enterprise_cmdb/governance/services/:id/lifecycle",
        to: "cmdb_governance#transition_service",
        as: :cmdb_governance_transition_service,
        constraints: { id: /[1-9][0-9]*/ }

  patch "enterprise_cmdb/governance/dependencies/:id",
        to: "cmdb_governance#decide_dependency",
        as: :cmdb_governance_decide_dependency,
        constraints: { id: /[1-9][0-9]*/ }

  post "enterprise_cmdb/governance/reconcile",
       to: "cmdb_governance#reconcile",
       as: :cmdb_governance_reconcile



  # ==========================================================
  # 1. AUTHENTICATION - DEVISE / ACTIVE DIRECTORY
  # ==========================================================

  devise_for :users,
             skip: :all,
             controllers: {
               sessions: "users/sessions"
             }

  devise_scope :user do
    get "users/sign_in",
        to: "users/sessions#new",
        as: :new_user_session

    post "users/sign_in",
         to: "users/sessions#create",
         as: :user_session

    delete "users/sign_out",
           to: "users/sessions#destroy",
           as: :destroy_user_session
  end

  # ==========================================================
  # 2. MAIN DASHBOARD
  # ==========================================================

  root "dashboard#index"

  get "dashboard",
      to: "dashboard#index"

  # ==========================================================
  # 3. CORPORATE APPLICATION DIRECTORY
  # ==========================================================

  resources :portal_applications,
            only: [:index]

  # ==========================================================
  # 4. ACTIVE DIRECTORY
  # ==========================================================

  resources :directory_users,
            only: [:index, :show]

  # Stage 5f.8h - Enterprise Directory User Management
  #
  # Persistent multi-domain directory inventory.
  # Existing username-based directory profiles remain available.
  # Discovery mutations require POST and controller authorisation.

  get "enterprise_directory_users/discovery_history",
      to: "enterprise_directory_users#discovery_history",
      as: :enterprise_directory_user_discovery_history

  get "enterprise_directory_users/discovery_status/:id",
      to: "enterprise_directory_users#discovery_status",
      as: :enterprise_directory_user_discovery_status,
      constraints: { id: /[1-9][0-9]*/ }

  post "enterprise_directory_users/start_discovery",
       to: "enterprise_directory_users#start_discovery",
       as: :start_enterprise_directory_user_discovery

  post "enterprise_directory_users/cancel_discovery/:id",
       to: "enterprise_directory_users#cancel_discovery",
       as: :cancel_enterprise_directory_user_discovery,
       constraints: { id: /[1-9][0-9]*/ }

  resources :enterprise_directory_users,
            only: %i[index show],
            constraints: { id: /[1-9][0-9]*/ }

  # Stage 5g WP4 - Persistent enterprise group inventory
  # Stage 5g WP4B - Group discovery operations

  get "enterprise_directory_groups/discovery_history",
      to: "enterprise_directory_groups#discovery_history",
      as: :enterprise_directory_group_discovery_history

  get "enterprise_directory_groups/discovery_status/:id",
      to: "enterprise_directory_groups#discovery_status",
      as: :enterprise_directory_group_discovery_status,
      constraints: { id: /[1-9][0-9]*/ }

  post "enterprise_directory_groups/start_discovery",
       to: "enterprise_directory_groups#start_discovery",
       as: :start_enterprise_directory_group_discovery

  post "enterprise_directory_groups/cancel_discovery/:id",
       to: "enterprise_directory_groups#cancel_discovery",
       as: :cancel_enterprise_directory_group_discovery,
       constraints: { id: /[1-9][0-9]*/ }

  get "enterprise_directory_groups/:id/nested_memberships",
      to: "enterprise_directory_groups#nested_memberships",
      as: :enterprise_directory_group_nested_memberships,
      constraints: { id: /[1-9][0-9]*/ }

  resources :enterprise_directory_groups,
            only: %i[index show],
            constraints: { id: /[1-9][0-9]*/ }

  resources :directory_groups,
            only: [:index, :show]

  resources :directory_computers,
            only: [:index, :show]

  # Stage 5c.3 - Enterprise Directory Forest Management
  resources :directory_forests,
            only: %i[index show new create edit update]

  # Stage 5c.5 - Enterprise Directory Domain Management
  resources :directory_domains,
            only: %i[index show new create edit update]

  # Stage 5d.6c - Domain Controller Inventory
  resources :directory_domain_controllers,
            only: %i[index show]

  # Stage 5e.7d - Active Directory Trust Inventory
  #
  # Inventory access: directory_read
  # Discovery management: directory_discover
  # Authorisation enforced by DirectoryTrustsController.
  #
  # Cancellation operates on a discovery run identifier.
  resources :directory_trusts,
            only: %i[index show],
            constraints: { id: /[1-9][0-9]*/ } do

    collection do
      post :discover

      post ":run_id/cancel_discovery",
           action: :cancel_discovery,
           as: :cancel_discovery,
           constraints: { run_id: /[1-9][0-9]*/ }
    end

  end

  # Stage 5d.8c - Directory Discovery Execution
  resources :directory_discovery_runs,
            only: %i[index show create] do
    post :cancel, on: :member
  end

  # ==========================================================
  # 5. INFRASTRUCTURE ASSET MANAGEMENT
  # ==========================================================

  # Stage 5i WP5 - Enterprise Infrastructure Management
  get "enterprise_infrastructure",
      to: "enterprise_infrastructure#index",
      as: :enterprise_infrastructure

  get "enterprise_infrastructure/discovery",
      to: "enterprise_infrastructure#discovery",
      as: :enterprise_infrastructure_discovery

  get "enterprise_infrastructure/assets/:id",
      to: "enterprise_infrastructure#asset",
      as: :enterprise_infrastructure_asset,
      constraints: { id: /[1-9][0-9]*/ }

  get "enterprise_infrastructure/inventory/:dataset",
      to: "enterprise_infrastructure#inventory",
      as: :enterprise_infrastructure_inventory,
      constraints: { dataset: /services|topology|configurations/ }

  get "enterprise_infrastructure/inventory/:dataset/:id",
      to: "enterprise_infrastructure#show",
      as: :enterprise_infrastructure_record,
      constraints: {
        dataset: /services|topology|configurations/,
        id: /[1-9][0-9]*/
      }

  resources :infrastructure_discovery_runs,
            only: %i[index show create] do
    post :cancel, on: :member
  end

  resources :infrastructure_assets, except: [:destroy] do
    collection do
      post :check_all_connectivity
    end

    member do
      get :history
      patch :retire
      post :check_connectivity
    end
  end

  # ==========================================================
  # 6. INFRASTRUCTURE INCIDENT MANAGEMENT
  # ==========================================================

  resources :infrastructure_incidents,
            only: [:index, :show] do
    member do
      patch :acknowledge
      patch :assign
      patch :resolve
    end
  end

  # ==========================================================
  # 7. INFRASTRUCTURE MONITORING & REPORTING
  # ==========================================================

  namespace :infrastructure do

    # --------------------------------------------------------
    # Phase 2D.8.2.6
    # Infrastructure Monitoring Dashboard
    # --------------------------------------------------------

    get "monitoring",
        to: "monitoring#index",
        as: :monitoring

    # --------------------------------------------------------
    # Phase 2D.8.2.3 - 2D.8.2.5
    # Infrastructure Availability Reporting
    # --------------------------------------------------------

    get "availability",
        to: "availability#index",
        as: :availability

    # --------------------------------------------------------
    # Phase 2D.8.2.7
    # Infrastructure Availability Alert Management
    # --------------------------------------------------------

    resources :availability_alerts,
              only: [:index, :show] do
      member do
        patch :acknowledge
      end
    end

    # --------------------------------------------------------
    # Phase 2D.8.2.10
    # Operational Audit & Reporting
    # --------------------------------------------------------

    get "operational_reports",
        to: "operational_reports#index",
        as: :operational_reports

    # --------------------------------------------------------
    # Phase 2D.8.2.11
    # Infrastructure Monitoring Analytics & Trends
    # --------------------------------------------------------

    get "analytics",
        to: "analytics#index",
        as: :analytics

    # --------------------------------------------------------
    # Phase 2D.8.2.12
    # Infrastructure Executive Dashboard
    # --------------------------------------------------------

    get "executive_dashboard",
        to: "executive_dashboard#index",
        as: :executive_dashboard

    # ========================================================
    # NOTIFICATION MANAGEMENT
    # ========================================================
    #
    # Static notification routes must precede the dynamic
    # notifications resource.
    # ========================================================

    # --------------------------------------------------------
    # Phase 2D.8.4.3.4
    # Advanced Notification Failure Investigation
    # --------------------------------------------------------

    get "notifications/job_failures",
        to: "notification_job_failures#index",
        as: :notification_job_failures

    get "notifications/job_failures/:id",
        to: "notification_job_failures#show",
        as: :notification_job_failure,
        constraints: { id: /\d+/ }

    # --------------------------------------------------------
    # Phase 2D.8.4.3.5
    # Notification Operational Analytics & Trends
    # --------------------------------------------------------

    get "notifications/analytics",
        to: "notification_analytics#index",
        as: :notification_analytics

    # --------------------------------------------------------
    # Phase 2D.8.4.3.6
    # Notification Reporting & CSV Export
    # --------------------------------------------------------

    get "notifications/reports",
        to: "notification_reports#index",
        as: :notification_reports

    # --------------------------------------------------------
    # Phase 2D.8.4.3.7 - 2D.8.4.3.8
    # Notification Operations & Health Indicators
    # --------------------------------------------------------

    get "notifications/operations",
        to: "notification_operations#index",
        as: :notification_operations

    # --------------------------------------------------------
    # Phase 2D.8.4.3.9 - 2D.8.4.3.10
    # Notification Retention Assessment & Governance
    #
    # Read-only retention assessment dashboard.
    # --------------------------------------------------------

    get "notifications/retention",
        to: "notification_retention#index",
        as: :notification_retention

    # --------------------------------------------------------
    # Phase 2D.8.4.3.11.2c
    # Retention Governance Security Verification
    #
    # Read-only administrator security dashboard.
    #
    # Includes:
    #   - Policy approval evidence assessment
    #   - Legal hold audit consistency
    #   - Append-only audit trigger verification
    #   - Governance security findings
    #
    # Does not modify policies or legal holds.
    # Does not enable notification disposal.
    # --------------------------------------------------------

    get "notifications/governance_security",
        to: "notification_governance_security#index",
        as: :notification_governance_security

    # ========================================================
    # Phase 2D.8.4.3.11.2d - 2D.8.4.3.11.2e
    # GOVERNANCE COMPLIANCE REPORTING & EVIDENCE INTEGRITY
    # ========================================================
    #
    # Administrator-only access enforced by controller.
    #
    # Includes:
    #   - Consolidated governance compliance dashboard
    #   - Retention policy evidence
    #   - Policy audit events
    #   - Legal hold lifecycle evidence
    #   - Legal hold audit events
    #   - Individual CSV exports
    #   - Consolidated TAR.GZ evidence archive
    #   - JSON integrity manifest with SHA-256 checksums
    #
    # Read-only reporting functionality.
    # No automatic deletion or archival.
    # ========================================================

    # --------------------------------------------------------
    # Governance Compliance Dashboard
    # --------------------------------------------------------

    get "notifications/governance_compliance",
        to: "notification_governance_compliance#index",
        as: :notification_governance_compliance

    # --------------------------------------------------------
    # Phase 2D.8.4.3.11.2e
    # Consolidated Governance Evidence Bundle
    #
    # Must precede the dynamic CSV export route.
    # --------------------------------------------------------

    get "notifications/governance_compliance/evidence_bundle",
        to: "notification_governance_compliance#evidence_bundle",
        as: :notification_governance_evidence_bundle

    # --------------------------------------------------------
    # Individual Governance Evidence CSV Export
    # --------------------------------------------------------

    get "notifications/governance_compliance/export/:section",
        to: "notification_governance_compliance#export",
        as: :notification_governance_compliance_export

    # ========================================================
    # Phase 2D.8.4.3.11.1 - 2D.8.4.3.11.2a
    # RETENTION GOVERNANCE ADMINISTRATION
    # ========================================================
    #
    # Administrator-only access enforced by controllers.
    #
    # Retention policies:
    #   - List policies
    #   - View policy details and audit history
    #   - Create draft policies
    #   - Approve policies
    #   - Suspend policies
    #   - Enforce independent policy approval
    #
    # No automatic deletion or archival.
    # ========================================================

    resources :notification_retention_policies,
              only: [:index, :show, :new, :create] do

      member do
        patch :approve
        patch :suspend
      end

    end

    # ========================================================
    # Phase 2D.8.4.3.11.1 - 2D.8.4.3.11.2b
    # LEGAL HOLD GOVERNANCE
    # ========================================================
    #
    # Administrator-only access enforced by controllers.
    #
    # Legal holds:
    #   - List registered legal holds
    #   - Register new legal holds
    #   - Release legal holds through controlled workflow
    #   - Enforce separation of duties for release
    #   - Record release justification and audit evidence
    #
    # Releasing a legal hold does not delete notifications.
    # ========================================================

    resources :notification_legal_holds,
              only: [:index, :new, :create] do

      member do
        patch :release
      end

    end

    # --------------------------------------------------------
    # Phase 2D.8.2.13
    # Infrastructure Notifications & Escalation
    #
    # Phase 2D.8.3.2
    # Notification Centre & Delivery Audit Trail
    #
    # Phase 2D.8.4.3.3
    # Notification Processing Diagnostics
    #
    # Keep this dynamic resource after the static
    # notification routes.
    # --------------------------------------------------------

    resources :notifications,
              only: [:index, :show],
              constraints: { id: /\d+/ }

  end

  # ==========================================================
  # 8. PORTAL ADMINISTRATION
  # ==========================================================

  namespace :admin do
    resources :portal_applications,
              except: [:show]
  end

  # ==========================================================
  # 9. APPLICATION HEALTH CHECK
  # ==========================================================

  get "up",
      to: "rails/health#show",
      as: :rails_health_check

end
