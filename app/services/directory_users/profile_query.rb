# frozen_string_literal: true

module DirectoryUsers
  class ProfileQuery
    class QueryError < StandardError; end

    MAX_RECORD_ID = 9_223_372_036_854_775_807

    GUID_FORMAT = /\A[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}\z/i

    ACCOUNT_TYPE_FLAGS = {
      temporary_duplicate: 0x0100,
      normal: 0x0200,
      interdomain_trust: 0x0800,
      workstation_trust: 0x1000,
      server_trust: 0x2000
    }.freeze

    OTHER_ACCOUNT_TYPE_MASK =
      ACCOUNT_TYPE_FLAGS.fetch(:temporary_duplicate) |
      ACCOUNT_TYPE_FLAGS.fetch(:workstation_trust) |
      ACCOUNT_TYPE_FLAGS.fetch(:server_trust)

    attr_reader :id, :domain_id, :object_guid

    def initialize(
      id: nil,
      domain_id: nil,
      object_guid: nil
    )
      if !id.nil?
        unless domain_id.nil? && object_guid.nil?
          raise QueryError, "Conflicting profile identifiers"
        end

        @id = normalise_id(id, "Directory user")
      else
        if domain_id.nil? || object_guid.nil?
          raise QueryError, "Domain and object GUID are required"
        end

        @domain_id = normalise_id(
          domain_id,
          "Directory domain"
        )

        @object_guid = normalise_guid(object_guid)
      end
    end

    def call
      relation = DirectoryUser.includes(
        { directory_domain: :directory_forest },
        :directory_discovery_run
      )

      if id
        relation.find(id)
      else
        relation.find_by!(
          directory_domain_id: domain_id,
          ad_object_guid: object_guid
        )
      end
    end

    def account_type(record)
      validate_record!(record)

      value = record.user_account_control

      return "Unknown" if value.nil?

      if (value & ACCOUNT_TYPE_FLAGS.fetch(:interdomain_trust)) != 0
        return "Interdomain Trust"
      end

      normal = (value & ACCOUNT_TYPE_FLAGS.fetch(:normal)) != 0

      if normal && (value & OTHER_ACCOUNT_TYPE_MASK).zero?
        return "Normal"
      end

      "Other"
    end

    def security_attributes(record)
      validate_record!(record)

      InventoryQuery::SECURITY_ATTRIBUTES.to_h do |attribute|
        [ attribute, record.public_send(attribute) ]
      end.freeze
    end

    def discovery_provenance(record)
      validate_record!(record)

      run = record.directory_discovery_run

      {
        discovery_status: record.discovery_status,
        first_discovered_at: record.first_discovered_at,
        last_discovered_at: record.last_discovered_at,
        last_successful_discovery_at: record.last_successful_discovery_at,
        discovery_run_id: run&.id,
        discovery_run_type: run&.discovery_type,
        discovery_run_status: run&.status,
        discovery_trigger_type: run&.trigger_type
      }.freeze
    end

    private

    def normalise_id(value, label)
      number =
        case value
        when Integer
          value
        when String
          unless value.valid_encoding? &&
                 value.ascii_only? &&
                 value.bytesize <= 19 &&
                 value.match?(/\A[0-9]+\z/)
            raise QueryError, "#{label} identifier is invalid"
          end

          value.to_i
        else
          raise QueryError, "#{label} identifier is invalid"
        end

      unless number.between?(1, MAX_RECORD_ID)
        raise QueryError, "#{label} identifier is outside the permitted range"
      end

      number
    end

    def normalise_guid(value)
      unless value.is_a?(String) &&
             value.valid_encoding? &&
             value.ascii_only? &&
             value.bytesize == 36 &&
             value.match?(GUID_FORMAT)
        raise QueryError, "Active Directory object GUID is invalid"
      end

      guid = value.downcase

      if guid == "00000000-0000-0000-0000-000000000000"
        raise QueryError, "Active Directory object GUID cannot be zero"
      end

      guid.freeze
    end

    def validate_record!(record)
      unless record.is_a?(DirectoryUser) && record.persisted?
        raise QueryError, "A persistent directory user is required"
      end
    end
  end
end
