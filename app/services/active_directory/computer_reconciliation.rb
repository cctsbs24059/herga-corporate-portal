# frozen_string_literal: true

module ActiveDirectory
  class ComputerReconciliation
    class ReconciliationError < StandardError; end
    class IdentityConflict < ReconciliationError; end

    Result = Struct.new(
      :domain_id,
      :discovered,
      :created,
      :updated,
      :unchanged,
      :controllers_linked,
      :controllers_already_linked,
      :retired_preserved,
      :warnings,
      keyword_init: true
    )

    def initialize(domain:, discovery_result:, discovery_run: nil)
      @domain = domain
      @result = discovery_result
      @discovery_run = discovery_run

      if @discovery_run &&
         (!@discovery_run.is_a?(DirectoryDiscoveryRun) ||
          !@discovery_run.persisted? ||
          @discovery_run.discovery_type != "Infrastructure" ||
          @discovery_run.directory_domain_id != @domain.id ||
          !@discovery_run.running?)

        raise ReconciliationError, "Invalid infrastructure discovery run"
      end

      unless @domain.is_a?(DirectoryDomain) &&
             @domain.persisted?
        raise ReconciliationError, "Registered domain required"
      end

      unless @result.is_a?(ComputerDiscovery::Result) &&
             @result.domain_id == @domain.id
        raise ReconciliationError, "Discovery domain mismatch"
      end

      unless @result.discovered_at.respond_to?(:to_time) &&
             @result.discovered_at <= 5.minutes.from_now
        raise ReconciliationError, "Invalid observation timestamp"
      end
    end

    def call
      counters = {
        created: 0,
        updated: 0,
        unchanged: 0,
        controllers_linked: 0,
        controllers_already_linked: 0,
        retired_preserved: 0
      }

      warnings = []

      InfrastructureAsset.transaction(requires_new: true) do
        @domain.lock!

        unless @domain.discovery_ready?
          raise ReconciliationError, "Domain discovery unavailable"
        end

        InfrastructureAsset.connection.execute(
          "LOCK TABLE infrastructure_assets IN SHARE ROW EXCLUSIVE MODE"
        )

        @result.entries.each do |entry|
          validate_entry!(entry)

          asset = resolve_asset(entry)

          if asset.persisted? && asset.status == "Retired"
            counters[:retired_preserved] += 1
            next
          end

          new_record = asset.new_record?

          if asset.last_directory_discovered_at.present? &&
             asset.last_directory_discovered_at > @result.discovered_at
            raise ReconciliationError,
                  "Stale observation for asset #{asset.id}"
          end

          assign_directory_attributes(asset, entry)

          raw_changes = asset.changes_to_save.keys.sort

          unless asset.valid?
            raise ActiveRecord::RecordInvalid.new(asset)
          end

          normalised_changes = asset.changes_to_save.keys.sort

          business_changed = asset.has_changes_to_save?

          unless new_record
            if raw_changes != normalised_changes
              puts [
                "Normalisation adjustment",
                "asset_id=#{asset.id}",
                "hostname=#{asset.hostname}",
                "before=#{raw_changes.join(',')}",
                "after=#{normalised_changes.join(',')}"
              ].join(" | ")
            end

            if business_changed
              puts [
                "Business attribute changes",
                "asset_id=#{asset.id}",
                "hostname=#{asset.hostname}",
                "attributes=#{normalised_changes.join(',')}"
              ].join(" | ")
            end
          end

          asset.first_directory_discovered_at ||=
            @result.discovered_at

          asset.last_directory_discovered_at =
            @result.discovered_at

          asset.directory_discovery_status = "Successful"

          asset.directory_discovery_error = nil

          if @discovery_run
            asset.directory_discovery_run = @discovery_run
          end

          asset.save! if asset.has_changes_to_save?

          if new_record
            counters[:created] += 1
          elsif business_changed
            counters[:updated] += 1
          else
            counters[:unchanged] += 1
          end

          correlate_controller!(
            asset,
            entry,
            counters,
            warnings
          )

          entry.fetch(:normalisation_warnings, []).each do |warning|
            warnings << "#{entry.fetch(:hostname)}: #{warning}"
          end
        end
      end

      Result.new(
        domain_id: @domain.id,
        discovered: @result.count,
        **counters,
        warnings: warnings.freeze
      ).freeze
    end

    private

    def validate_entry!(entry)
      required = %i[
        ad_object_guid
        ad_object_sid
        hostname
        ad_computer_account_name
        distinguished_name
        ad_user_account_control
        ad_enabled
        asset_type
        domain_controller
      ]

      unless entry.is_a?(Hash) &&
             required.all? { |key| entry.key?(key) }
        raise ReconciliationError, "Incomplete computer observation"
      end

      unless entry[:ad_object_guid].to_s.match?(
        /\A[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}\z/i
      )
        raise ReconciliationError, "Invalid computer GUID"
      end

      unless entry[:ad_object_sid].to_s.match?(
        /\AS-1-5-21-\d+-\d+-\d+-\d+\z/
      )
        raise ReconciliationError, "Invalid computer SID"
      end

      base = @domain.dns_name.split(".").map do |label|
        "DC=#{label}"
      end.join(",")

      dn = entry.fetch(:distinguished_name).to_s

      unless dn.downcase.end_with?(",#{base.downcase}")
        raise ReconciliationError, "Computer outside domain"
      end

      prefix = dn[0, dn.length - base.length - 1]

      if prefix.match?(/(?:\A|,)\s*DC\s*=/i)
        raise ReconciliationError, "Unexpected child naming context"
      end
    end

    def resolve_asset(entry)
      guid_matches = InfrastructureAsset.where(
        ad_object_guid: entry.fetch(:ad_object_guid)
      ).to_a

      sid_matches = InfrastructureAsset.where(
        ad_object_sid: entry.fetch(:ad_object_sid)
      ).to_a

      fqdn_matches =
        if entry[:fqdn].present?
          InfrastructureAsset.where(
            "LOWER(fqdn) = ?",
            entry[:fqdn].downcase
          ).to_a
        else
          []
        end

      candidates = (
        guid_matches + sid_matches + fqdn_matches
      ).uniq

      if candidates.length > 1
        raise IdentityConflict,
              "Multiple asset identities for #{entry[:hostname]}"
      end

      asset = candidates.first

      return new_asset unless asset

      asset.lock!

      unless asset.source == "Active Directory"
        raise IdentityConflict,
              "Manual asset collision: #{asset.id}"
      end

      if asset.directory_domain_id.present? &&
         asset.directory_domain_id != @domain.id
        raise IdentityConflict,
              "Cross-domain asset collision: #{asset.id}"
      end

      if asset.ad_object_guid.present? &&
         !asset.ad_object_guid.casecmp?(entry[:ad_object_guid])
        raise IdentityConflict,
              "GUID conflict for asset #{asset.id}"
      end

      if asset.ad_object_sid.present? &&
         asset.ad_object_sid != entry[:ad_object_sid]
        raise IdentityConflict,
              "SID conflict for asset #{asset.id}"
      end

      asset
    end

    def new_asset
      InfrastructureAsset.new(
        source: "Active Directory",
        environment: "Other",
        status: "Active"
      )
    end

    def assign_directory_attributes(asset, entry)
      type = entry.fetch(:asset_type)

      unless InfrastructureAsset::ASSET_TYPES.include?(type)
        raise ReconciliationError,
              "Unsupported infrastructure classification: #{type}"
      end

      attributes = {
        directory_domain_id: @domain.id,
        ad_object_guid: entry.fetch(:ad_object_guid),
        ad_object_sid: entry.fetch(:ad_object_sid),
        hostname: entry.fetch(:hostname),
        ad_computer_account_name:
          entry.fetch(:ad_computer_account_name),
        ad_user_account_control:
          entry.fetch(:ad_user_account_control),
        ad_enabled: entry.fetch(:ad_enabled),
        asset_type: type,
        ad_created_at: entry[:ad_created_at],
        ad_changed_at: entry[:ad_changed_at],
        ad_operating_system_service_pack:
          entry[:ad_operating_system_service_pack]
      }

      optional_attributes = {
        fqdn: entry[:fqdn],
        operating_system: entry[:operating_system],
        operating_system_version:
          entry[:ad_operating_system_version]
      }

      optional_attributes.each do |attribute, value|
        attributes[attribute] = value if value.present?
      end

      asset.assign_attributes(attributes)

      if asset.new_record?
        asset.description = entry[:description]
      end
    end

    def correlate_controller!(asset, entry, counters, warnings)
      linked = DirectoryDomainController.find_by(
        infrastructure_asset_id: asset.id
      )

      unless entry.fetch(:domain_controller)
        if linked
          warnings << "Existing controller link retained for #{asset.id}"
        end

        return
      end

      if entry[:fqdn].blank?
        warnings << "Controller FQDN unavailable for #{asset.id}"
        return
      end

      controllers = DirectoryDomainController.where(
        directory_domain_id: @domain.id
      ).where(
        "LOWER(fqdn) = ?",
        entry[:fqdn].downcase
      ).lock.to_a

      if controllers.length > 1
        raise IdentityConflict,
              "Multiple controller matches for asset #{asset.id}"
      end

      controller = controllers.first

      unless controller
        warnings << "Controller inventory match unavailable for #{asset.id}"
        return
      end

      if controller.ad_object_guid.present? &&
         !controller.ad_object_guid.casecmp?(entry[:ad_object_guid])
        raise IdentityConflict,
              "Controller GUID conflict: #{controller.id}"
      end

      if linked && linked.id != controller.id
        raise IdentityConflict,
              "Asset linked to another controller: #{asset.id}"
      end

      if controller.infrastructure_asset_id == asset.id
        counters[:controllers_already_linked] += 1
        return
      end

      if controller.infrastructure_asset_id.present?
        raise IdentityConflict,
              "Controller already linked to another asset: #{controller.id}"
      end

      if asset.directory_site_id.present? &&
         controller.directory_site_id.present? &&
         asset.directory_site_id != controller.directory_site_id
        raise IdentityConflict,
              "Controller site conflict: #{controller.id}"
      end

      controller.update!(infrastructure_asset: asset)

      counters[:controllers_linked] += 1
    end
  end
end
