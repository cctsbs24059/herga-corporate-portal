module Itsm
  class Catalogue
    CATEGORIES = {
      "Incident" => {
        "identity" => "Identity and Authentication",
        "network" => "Network Connectivity",
        "server" => "Server Infrastructure",
        "virtualisation" => "Virtualisation",
        "storage" => "File and Storage Services",
        "application" => "Application Services",
        "database" => "Database Services",
        "security" => "Security Services",
        "remote_access" => "Remote Access",
        "endpoint" => "End User Computing",
        "dns" => "DNS and Name Resolution",
        "other" => "Other Incident"
      },
      "ServiceRequest" => {
        "access" => "Access Request",
        "account" => "Account Administration",
        "software" => "Software Request",
        "hardware" => "Hardware Request",
        "storage" => "Storage Request",
        "information" => "Information Request",
        "other" => "Other Service Request"
      },
      "Problem" => {
        "recurring" => "Recurring Incident",
        "availability" => "Service Availability",
        "performance" => "Performance Degradation",
        "configuration" => "Configuration Defect",
        "capacity" => "Capacity Constraint",
        "other" => "Other Problem"
      }
    }.freeze

    GROUPS = {
      "SERVICE_DESK" => "Enterprise Service Desk",
      "IDENTITY" => "Identity and Directory Services",
      "INFRASTRUCTURE" => "Enterprise Infrastructure",
      "NETWORK" => "Network Services",
      "APPLICATIONS" => "Application Services",
      "DATABASE" => "Database Services",
      "SECURITY" => "Information Security",
      "ENDPOINT" => "End User Computing"
    }.freeze

    REQUESTS = {
      "ACCOUNT_ACCESS" => "Account Access Request",
      "GROUP_ACCESS" => "Security Group Membership Request",
      "PASSWORD_ASSISTANCE" => "Password Assistance",
      "FILE_ACCESS" => "File Share Access Request",
      "REMOTE_ACCESS" => "Remote Workplace Access",
      "SOFTWARE" => "Software Installation Request",
      "HARDWARE" => "Hardware Provisioning Request",
      "STORAGE" => "Storage Allocation Request",
      "VM_PROVISIONING" => "Virtual Machine Provisioning Request",
      "GENERAL_SUPPORT" => "General IT Support Request"
    }.freeze

    def self.install!
      raise "Development environment required" unless Rails.env.development?

      ApplicationRecord.transaction do
        CATEGORIES.each do |type, categories|
          categories.each do |code, name|
            ItsmCategory.find_or_create_by!(
              code: "#{type.underscore}_#{code}"
            ) do |record|
              record.name = name
              record.ticket_type = type
              record.active = true
            end
          end
        end

        GROUPS.each do |code, name|
          ItsmAssignmentGroup.find_or_create_by!(code: code) do |record|
            record.name = name
            record.active = false
          end
        end

        REQUESTS.each do |code, name|
          ItsmServiceCatalogueItem.find_or_create_by!(code: code) do |record|
            record.name = name
            record.description = "Proposed catalogue item: #{name}"
            record.status = "Draft"
            record.approval_required = true
          end
        end

        {
          categories: ItsmCategory.count,
          assignment_groups: ItsmAssignmentGroup.count,
          catalogue_items: ItsmServiceCatalogueItem.count
        }
      end
    end
  end
end
