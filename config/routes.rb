# frozen_string_literal: true

# ============================================================
# HERGA CORPORATE PORTAL
# Application Routing Configuration
# ============================================================

Rails.application.routes.draw do
  get "enterprise_operational_intelligence",
      to: "enterprise_operational_intelligence#index",
      as: :enterprise_operational_intelligence

  get "enterprise_operations", to: "enterprise_operations#index", as: :enterprise_operations
  post "enterprise_operations/operate", to: "enterprise_operations#operate", as: :operate_enterprise_operations

  get "enterprise_monitoring/admin", to: "enterprise_monitoring_admin#index", as: :enterprise_monitoring_admin
  post "enterprise_monitoring/admin/operate", to: "enterprise_monitoring_admin#operate", as: :operate_enterprise_monitoring_admin

  get "enterprise_monitoring", to: "enterprise_monitoring#index", as: :enterprise_monitoring


  resource :enterprise_cyber_intelligence,
           only: [],
           controller: "enterprise_cyber_intelligence" do
    get :index, path: "", on: :collection
    get :export, on: :collection
  end


  resources :enterprise_cyber_patches,
    only: %i[index show] do
    collection do
      post :operate
    end
  end


  resources :enterprise_cyber_incidents,
    only: %i[index new create show] do
    member do
      post :operate
    end
  end


  resources :enterprise_cyber_compliance, only: %i[index show] do
    collection do
      post :operate
    end
  end


  resources :enterprise_cyber_assessments, only: %i[index show] do
    collection do
      post :operate
    end
  end


  resources :enterprise_cybersecurity,
            only: %i[index new create show] do
    member do
      post :operate
    end
  end

  get "enterprise_grc_reporting", to: "enterprise_grc_reporting#index", as: :enterprise_grc_reporting
  get "enterprise_grc_reporting/export", to: "enterprise_grc_reporting#export", as: :export_enterprise_grc_reporting


  resources :enterprise_grc_assurance, only: %i[index show] do
    collection do
      post :operate
    end
  end


  resources :enterprise_grc_controls,
    only: %i[index new create show] do
    member do
      post :operate
    end
  end


  resources :enterprise_grc, only: %i[index show new create] do
    collection do
      get :administration
      post :configure
    end

    member do
      post :operate
    end
  end


  get "enterprise_change_reporting",
    to: "enterprise_change_reporting#index",
    as: :enterprise_change_reporting

  get "enterprise_change_reporting/export",
    to: "enterprise_change_reporting#export",
    as: :export_enterprise_change_reporting

  post "enterprise_change_reporting/:subject_type/:id/review",
    to: "enterprise_change_reporting#review",
    as: :review_enterprise_change_reporting

  post "enterprise_change_reporting/:subject_type/:id/close",
    to: "enterprise_change_reporting#close",
    as: :close_enterprise_change_reporting



  resources :enterprise_releases, only: [ :index, :new, :create, :show ] do
    member do
      post ":operation",
        action: :operate,
        constraints: {
          operation: /link_change|plan|assess|start|complete|fail|rollback|reopen_plan|cancel/
        },
        as: :operate
    end
  end



  get "enterprise_change_scheduling",
    to: "enterprise_change_scheduling#index",
    as: :enterprise_change_scheduling

  post "enterprise_change_scheduling/windows",
    to: "enterprise_change_scheduling#window",
    as: :configure_change_window

  post "enterprise_change_scheduling/:id/:operation",
    to: "enterprise_change_scheduling#operate",
    constraints: {
      operation: /schedule|unschedule|start|complete|fail|rollback/
    },
    as: :operate_change_scheduling



  # Stage 8 WP3 - Change Risk and CAB Governance
  get "enterprise_change_governance",
    to: "enterprise_change_governance#index",
    as: :enterprise_change_governance

  post "enterprise_change_governance/membership",
    to: "enterprise_change_governance#membership",
    as: :configure_change_cab_membership

  post "enterprise_changes/:id/risk_assessment",
    to: "enterprise_change_governance#assess",
    as: :assess_enterprise_change_risk


  # Stage 8 - Enterprise Change Management
  resources :enterprise_changes, only: %i[index new create show] do
    post ":operation",
      action: :operate,
      on: :member,
      as: :operation,
      constraints: { operation: /plan|link_ci|link_ticket|transition/ }
  end


  get "/enterprise_itsm/reporting",
      to: "enterprise_itsm_reporting#index",
      as: :enterprise_itsm_reporting

  get "/enterprise_itsm/reporting/exposures",
      to: "enterprise_itsm_reporting#exposures",
      as: :enterprise_itsm_exposures

  get "/enterprise_itsm/reporting/tickets/:id/impact",
      to: "enterprise_itsm_reporting#ticket_impact",
      as: :enterprise_itsm_ticket_impact

  get "/enterprise_itsm/reporting/configuration_items/:id/history",
      to: "enterprise_itsm_reporting#configuration_history",
      as: :enterprise_itsm_ci_history



  get "/enterprise_itsm/service_desk",
      to: "enterprise_service_desk#index",
      as: :enterprise_service_desk

  get "/enterprise_itsm/service_desk/queues",
      to: "enterprise_service_desk#queues",
      as: :service_desk_queues

  get "/enterprise_itsm/service_desk/groups",
      to: "enterprise_service_desk#groups",
      as: :service_desk_groups

  get "/enterprise_itsm/service_desk/policies",
      to: "enterprise_service_desk#policies",
      as: :service_desk_policies

  get "/enterprise_itsm/service_desk/escalations",
      to: "enterprise_service_desk#escalations",
      as: :service_desk_escalations

  get "/enterprise_itsm/service_desk/audit",
      to: "enterprise_service_desk#audit",
      as: :service_desk_audit

  post "/enterprise_itsm/service_desk/groups/:id/status",
       to: "enterprise_service_desk#group_operation",
       as: :service_desk_group_operation

  post "/enterprise_itsm/service_desk/groups/:id/membership",
       to: "enterprise_service_desk#membership_operation",
       as: :service_desk_membership_operation

  post "/enterprise_itsm/service_desk/policies",
       to: "enterprise_service_desk#register_policy",
       as: :service_desk_register_policy

  post "/enterprise_itsm/service_desk/policies/:id/status",
       to: "enterprise_service_desk#policy_operation",
       as: :service_desk_policy_operation



  get "enterprise_itsm/problems",
      to: "enterprise_problems#index",
      as: :enterprise_problems

  get "enterprise_itsm/problems/new",
      to: "enterprise_problems#new",
      as: :new_enterprise_problem

  get "enterprise_itsm/problems/recurring",
      to: "enterprise_problems#recurring",
      as: :recurring_enterprise_problems

  post "enterprise_itsm/problems",
       to: "enterprise_problems#create"

  get "enterprise_itsm/problems/:id",
      to: "enterprise_problems#show",
      as: :enterprise_problem

  post "enterprise_itsm/problems/:id/:action_name",
       to: "enterprise_problems#operate",
       constraints: {
         action_name: /assign|transition|investigate|correlate|unlink_incident|link_ci|unlink_ci|comment|register_error/
       },
       as: :enterprise_problem_operation

  get "enterprise_itsm/known_errors",
      to: "enterprise_problems#known_errors",
      as: :enterprise_known_errors

  post "enterprise_itsm/known_errors/:id/transition",
       to: "enterprise_problems#known_error_operation",
       as: :enterprise_known_error_operation




  # Stage 7 WP3B - Enterprise Service Request Management
  get "service_portal", to: "service_requests#index",
      as: :service_portal

  get "service_portal/catalogue", to: "service_requests#catalogue",
      as: :service_catalogue

  get "service_portal/catalogue/:id/request",
      to: "service_requests#new_request",
      as: :new_service_request

  post "service_portal/requests",
       to: "service_requests#create",
       as: :submit_service_request

  get "service_portal/requests",
      to: "service_requests#mine",
      as: :my_service_requests

  get "service_portal/requests/:id",
      to: "service_requests#show",
      as: :my_service_request

  post "service_portal/requests/:id/comment",
       to: "service_requests#communicate",
       as: :communicate_service_request

  post "service_portal/requests/:id/withdraw",
       to: "service_requests#withdraw",
       as: :withdraw_service_request

  get "enterprise_itsm/requests",
      to: "service_requests#register",
      as: :enterprise_service_requests

  get "enterprise_itsm/requests/:id",
      to: "service_requests#workspace",
      as: :enterprise_service_request

  post "enterprise_itsm/requests/:id/:operation",
       to: "service_requests#operate",
       constraints: {
         operation: /approve|assign|transition|comment|link_ci/
       },
       as: :enterprise_service_request_operation

  get "enterprise_itsm/catalogue",
      to: "service_requests#catalogue_admin",
      as: :service_catalogue_admin

  post "enterprise_itsm/catalogue/register",
       to: "service_requests#catalogue_operation",
       defaults: { operation: "register" },
       as: :register_catalogue_item

  post "enterprise_itsm/catalogue/:id/:operation",
       to: "service_requests#catalogue_operation",
       constraints: { operation: /update|transition/ },
       as: :catalogue_item_operation

  # Stage 7 WP2B - Enterprise IT Service Management
  get "enterprise_itsm",
      to: "enterprise_itsm#index",
      as: :enterprise_itsm

  get "enterprise_itsm/incidents",
      to: "enterprise_itsm#incidents",
      as: :enterprise_itsm_incidents

  get "enterprise_itsm/incidents/new",
      to: "enterprise_itsm#new_incident",
      as: :new_enterprise_itsm_incident

  post "enterprise_itsm/incidents",
       to: "itsm_incident_operations#create"

  get "enterprise_itsm/incidents/:id",
      to: "enterprise_itsm#incident",
      as: :enterprise_itsm_incident

  %w[
    transition priority major assign comment link_ci unlink_ci
  ].each do |operation|
    post "enterprise_itsm/incidents/:id/#{operation}",
         to: "itsm_incident_operations##{operation}",
         as: :"enterprise_itsm_incident_#{operation}"
  end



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

  resources :corporate_announcements, path: "announcements", only: %i[index show], constraints: { id: /\d+/ } do
    post :acknowledge, on: :member
  end

  get "security-audit", to: "security_audit#index", as: :security_audit

  get "dashboard",
      to: "dashboard#index"

  # ==========================================================
  # 3. CORPORATE APPLICATION DIRECTORY
  # ==========================================================

  resources :portal_applications,
            only: [ :index ]

  # ==========================================================
  # 4. ACTIVE DIRECTORY
  # ==========================================================

  resources :directory_users,
            only: [ :index, :show ]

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
            only: [ :index, :show ]

  resources :directory_computers,
            only: [ :index, :show ]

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
  # Enterprise integration read-only reporting.
  get "enterprise_integration",
      to: "enterprise_integration#index",
      as: :enterprise_integration

  get "enterprise_integration/context",
      to: "enterprise_integration#context",
      as: :enterprise_integration_context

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

  resources :infrastructure_assets, except: [ :destroy ] do
    collection do
      post :check_all_connectivity
    end

    member do
      get :history
      patch :retire
      post :check_connectivity
      patch :update_availability_policy
    end
  end

  # ==========================================================
  # 6. INFRASTRUCTURE INCIDENT MANAGEMENT
  # ==========================================================

  resources :infrastructure_incidents,
            only: [ :index, :show ] do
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
              only: [ :index, :show ] do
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
              only: [ :index, :show, :new, :create ] do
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
              only: [ :index, :new, :create ] do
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
              only: [ :index, :show ],
              constraints: { id: /\d+/ }
  end

  # ==========================================================
  # 8. PORTAL ADMINISTRATION
  # ==========================================================

  namespace :admin do
    resources :corporate_announcements, except: :destroy, constraints: { id: /\d+/ } do
      patch :archive, on: :member
    end

    resources :portal_applications,
              except: [ :show ]
  end

  # ==========================================================
  # 9. APPLICATION HEALTH CHECK
  # ==========================================================

  get "up",
      to: "rails/health#show",
      as: :rails_health_check
end
