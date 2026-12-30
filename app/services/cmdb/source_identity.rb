module Cmdb
  class SourceIdentity
    Result = Struct.new(
      :canonical_key,
      :classification,
      :name,
      :fqdn,
      :external_identifier,
      :properties,
      :merged,
      keyword_init: true
    )

    def self.call(record)
      new(record).call
    end

    def initialize(record)
      @record = record
    end

    def call
      asset = mergeable_asset
      canonical_record = asset || @record

      classification = ClassificationMapper.call(
        canonical_record
      )

      Result.new(
        canonical_key: canonical_key(canonical_record),
        classification: classification,
        name: display_name(canonical_record),
        fqdn: qualified_hostname(canonical_record),
        external_identifier: external_identifier(@record),
        properties: {
          "canonical_source_model" => canonical_record.class.name,
          "canonical_source_id" => canonical_record.id
        },
        merged: !asset.nil?
      )
    end

    private

    def canonical_key(record)
      "#{record.class.name.underscore}:#{record.id}"
    end

    def mergeable_asset
      eligible =
        @record.class.name == "DirectoryDomainController" ||
        (
          @record.class.name == "InfrastructureTopologyResource" &&
          @record.resource_type == "HyperVHost"
        )

      return unless eligible

      association = @record.class.reflect_on_all_associations(
        :belongs_to
      ).find do |reflection|
        !reflection.polymorphic? &&
          reflection.class_name == "InfrastructureAsset"
      end

      return unless association

      asset = @record.public_send(association.name)

      asset if asset.is_a?(InfrastructureAsset)
    end

    def display_name(record)
      candidates = %i[
        name
        dns_name
        fqdn
        hostname
        target_domain_name
        resource_key
        external_id
      ]

      candidates.each do |attribute|
        next unless record.respond_to?(attribute)

        value = record.public_send(attribute)

        next unless value.is_a?(String)
        next if value.strip.empty?

        return value.strip[0, 255]
      end

      "#{record.class.name} ##{record.id}"
    end

    def qualified_hostname(record)
      return unless record.is_a?(InfrastructureAsset)

      value = record.fqdn.to_s.strip.downcase.delete_suffix(".")

      value.presence
    end

    def external_identifier(record)
      %i[
        ad_object_guid
        object_guid
        resource_key
        external_id
        instance_key
      ].each do |attribute|
        next unless record.respond_to?(attribute)

        value = record.public_send(attribute)

        next unless value.is_a?(String)
        next if value.blank?

        return value[0, 255]
      end

      "#{record.class.name}:#{record.id}"
    end
  end
end
