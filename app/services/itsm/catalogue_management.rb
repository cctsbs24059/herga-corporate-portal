module Itsm
  class CatalogueManagement
    def initialize(actor:, roles:)
      @actor = actor
      @roles = roles
      authorize!
    end

    def register!(code:, name:, description:,
                  approval_required: true,
                  group_id: nil, business_service_id: nil)
      authorize!

      ApplicationRecord.transaction do
        item = ItsmServiceCatalogueItem.create!(
          code: code.to_s.strip.upcase,
          name: name.to_s.strip,
          description: description.to_s.strip,
          approval_required: boolean!(approval_required),
          itsm_assignment_group_id: group_id,
          cmdb_business_service_id: business_service_id,
          status: "Draft"
        )

        validate_service!(item)
        item
      end
    end

    def update!(item_id:, attributes:)
      authorize!

      allowed = %w[
        name description approval_required
        itsm_assignment_group_id cmdb_business_service_id
      ]

      values = attributes.to_h.stringify_keys

      unless (values.keys - allowed).empty?
        raise WorkflowConflict, "Unsupported catalogue attributes"
      end

      ApplicationRecord.transaction do
        item = ItsmServiceCatalogueItem.lock.find(item_id)

        unless item.status == "Draft"
          raise WorkflowConflict, "Only draft items may be amended"
        end

        if values.key?("approval_required")
          values["approval_required"] =
            boolean!(values["approval_required"])
        end

        item.assign_attributes(values)
        validate_service!(item)
        item.save!
        item
      end
    end

    def transition!(item_id:, status:)
      authorize!

      ApplicationRecord.transaction do
        item = ItsmServiceCatalogueItem.lock.find(item_id)

        permitted = {
          "Draft" => %w[Published Retired],
          "Published" => %w[Draft Retired],
          "Retired" => []
        }.fetch(item.status)

        unless permitted.include?(status)
          raise WorkflowConflict, "Invalid catalogue transition"
        end

        validate_service!(item) if status == "Published"

        item.update!(status: status)
        item
      end
    end

    private

    def authorize!
      RequestAuthorization.authorize!(
        actor: @actor,
        roles: @roles,
        permission: :catalogue
      )
    end

    def boolean!(value)
      return true if value == true || value == "true"
      return false if value == false || value == "false"

      raise ArgumentError, "Invalid approval requirement"
    end

    def validate_service!(item)
      if item.cmdb_business_service&.status == "Retired"
        raise WorkflowConflict, "Business service is retired"
      end
    end
  end
end
