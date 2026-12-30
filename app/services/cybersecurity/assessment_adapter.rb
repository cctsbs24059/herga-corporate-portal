require "json"
require "digest"
require "nokogiri"
require "time"
require "bigdecimal"

module Cybersecurity
  class AssessmentAdapter
    class AdapterError < StandardError; end

    MAX_BYTES = 10.megabytes
    MAX_OBSERVATIONS = 5_000

    FORMATS = %w[
      Generic Nessus Greenbone Microsoft
    ].freeze

    Result = Struct.new(
      :content,
      :source_sha256,
      :format,
      keyword_init: true
    )

    def self.call(content:, format:, assessed_at: nil)
      new(
        content: content,
        format: format,
        assessed_at: assessed_at
      ).call
    end

    def initialize(content:, format:, assessed_at:)
      @content = content
      @format = format.to_s
      @assessed_at = assessed_at
    end

    def call
      unless @content.is_a?(String) &&
             @content.bytesize.between?(1, MAX_BYTES)
        raise AdapterError, "Invalid source file size"
      end

      unless FORMATS.include?(@format)
        raise AdapterError, "Unsupported assessment format"
      end

      sha = Digest::SHA256.hexdigest(@content)

      if @format == "Generic"
        return Result.new(
          content: @content,
          source_sha256: sha,
          format: @format
        )
      end

      timestamp = assessment_timestamp!

      rows = case @format
      when "Nessus"
        nessus_rows
      when "Greenbone"
        greenbone_rows
      when "Microsoft"
        microsoft_rows
      end

      unless rows.length.between?(1, MAX_OBSERVATIONS)
        raise AdapterError, "Invalid observation population"
      end

      rows = consolidate(rows)

      normalised = JSON.generate(
        schema_version: 1,
        execution_id: "#{@format.upcase}-#{sha}",
        assessed_at: timestamp.iso8601,
        observations: rows
      )

      if normalised.bytesize > MAX_BYTES
        raise AdapterError, "Normalised assessment exceeds size limit"
      end

      Result.new(
        content: normalised,
        source_sha256: sha,
        format: @format
      )

    rescue Nokogiri::XML::SyntaxError,
           JSON::ParserError,
           ArgumentError => error
      raise AdapterError, "Invalid assessment source: #{error.message}"
    end

    private

    def assessment_timestamp!
      value = @assessed_at.to_s

      unless value.match?(
        /(?:Z|[+-]\d{2}:\d{2})\z/
      )
        raise AdapterError, "Assessment timestamp requires timezone"
      end

      timestamp = Time.iso8601(value)

      if timestamp > 5.minutes.from_now
        raise AdapterError, "Assessment timestamp is in the future"
      end

      timestamp
    end

    def xml_document
      source = @content.dup.force_encoding(Encoding::UTF_8)

      unless source.valid_encoding? &&
             !source.include?("\u0000")
        raise AdapterError, "Only valid UTF-8 XML is supported"
      end

      if source.match?(/<!\s*(DOCTYPE|ENTITY)\b/i)
        raise AdapterError, "XML DTD and entity declarations prohibited"
      end

      document = Nokogiri::XML(source) do |config|
        config.strict.nonet
      end

      if document.internal_subset || document.external_subset
        raise AdapterError, "XML document type prohibited"
      end

      document
    end

    def text(value, fallback = nil, maximum = 20_000)
      value = value.to_s.strip
      value = fallback.to_s if value.empty?

      if value.empty? ||
         value.length > maximum ||
         value.include?("\u0000")
        raise AdapterError, "Missing or oversized assessment field"
      end

      value
    end

    def node_text(node, path)
      node.at_xpath(path)&.text.to_s.strip
    end

    def score(value)
      return nil if value.nil? || value.to_s.strip.empty?

      result = BigDecimal(value.to_s)

      unless result.finite? &&
             result.between?(0, 10) &&
             result == result.round(1)
        raise AdapterError, "Invalid CVSS score"
      end

      result.to_f
    end

    def reference(provider, value)
      value = text(value, nil, 80).upcase

      unless value.match?(/\A[A-Z0-9][A-Z0-9:_.-]*\z/)
        raise AdapterError, "Invalid scanner vulnerability identifier"
      end

      "#{provider}:#{value}"
    end

    def hostname(value)
      identity = text(value, nil, 253)
        .downcase.delete_suffix(".")

      labels = identity.split(".")

      unless labels.length >= 2 &&
             identity.match?(/[a-z]/) &&
             labels.all? do |label|
               label.match?(
                 /\A[a-z0-9](?:[a-z0-9-]{0,61}[a-z0-9])?\z/
               )
             end
        raise AdapterError, "Explicit FQDN required: #{identity}"
      end

      identity
    end

    def observation(identity:, reference:, title:, description:,
                    remediation:, cvss:, evidence:, metadata: {})
      {
        identity_type: "fqdn",
        asset_identity: hostname(identity),
        vulnerability_reference: reference,
        title: text(title, nil, 200),
        description: text(description),
        remediation_guidance: text(remediation),
        cvss_score: score(cvss),
        evidence: text(evidence),
        adapter_metadata: metadata
      }
    end

    def nessus_rows
      document = xml_document

      unless document.root&.name == "NessusClientData_v2"
        raise AdapterError, "Invalid Nessus document root"
      end

      items = document.xpath(
        "/NessusClientData_v2/Report/ReportHost/ReportItem"
      )

      if items.length > MAX_OBSERVATIONS
        raise AdapterError, "Nessus observation limit exceeded"
      end

      items.map do |item|
        host = item.parent

        fqdn = node_text(
          host, "./HostProperties/tag[@name='host-fqdn']"
        )

        fqdn = host["name"] if fqdn.empty?

        plugin_id = item["pluginID"]

        cvss = node_text(item, "./cvss3_base_score")
        cvss = node_text(item, "./cvss_base_score") if cvss.empty?

        evidence = [
          "Nessus plugin: #{plugin_id}",
          "Reported host: #{host['name']}",
          "Port: #{item['port']}",
          "Protocol: #{item['protocol']}",
          node_text(item, "./plugin_output")
        ].join("\n")

        observation(
          identity: fqdn,
          reference: reference("NESSUS", plugin_id),
          title: item["pluginName"],
          description: node_text(item, "./description"),
          remediation: text(
            node_text(item, "./solution"),
            "Review scanner guidance and determine remediation."
          ),
          cvss: cvss,
          evidence: evidence,
          metadata: {
            provider: "Nessus",
            plugin_id: plugin_id,
            port: item["port"],
            protocol: item["protocol"],
            cves: item.xpath("./cve").map(&:text).uniq
          }
        )
      end
    end

    def greenbone_rows
      document = xml_document

      unless %w[report get_reports_response].include?(
        document.root&.name
      )
        raise AdapterError, "Invalid Greenbone document root"
      end

      items = document.xpath("//results/result")

      if items.length > MAX_OBSERVATIONS
        raise AdapterError, "Greenbone observation limit exceeded"
      end

      items.map do |item|
        fqdn = node_text(item, "./host/hostname")

        if fqdn.empty?
          fqdn = node_text(item, "./hostname")
        end

        nvt = item.at_xpath("./nvt")

        raise AdapterError, "Missing Greenbone NVT" unless nvt

        oid = nvt["oid"]

        title = node_text(item, "./name")
        title = node_text(nvt, "./name") if title.empty?

        description = node_text(item, "./description")

        remediation = node_text(nvt, "./solution")

        evidence = [
          "Greenbone NVT: #{oid}",
          "Reported port: #{node_text(item, './port')}",
          description
        ].join("\n")

        observation(
          identity: fqdn,
          reference: reference("GREENBONE", oid),
          title: title,
          description: description,
          remediation: text(
            remediation,
            "Review Greenbone assessment guidance."
          ),
          cvss: node_text(nvt, "./cvss_base"),
          evidence: evidence,
          metadata: {
            provider: "Greenbone",
            nvt_oid: oid,
            port: node_text(item, "./port"),
            reported_severity: node_text(item, "./severity"),
            cves: nvt.xpath("./refs/ref[@type='cve']")
              .map { |ref| ref["id"] }.compact.uniq
          }
        )
      end
    end

    def microsoft_rows
      payload = JSON.parse(@content, max_nesting: 20)

      unless payload.is_a?(Hash) &&
             payload["schema_version"] == 1 &&
             payload["source"] == "HERGA-Microsoft-Security"
        raise AdapterError, "Unsupported Microsoft exchange schema"
      end

      items = payload["findings"]

      unless items.is_a?(Array) &&
             items.length.between?(1, MAX_OBSERVATIONS)
        raise AdapterError, "Invalid Microsoft finding population"
      end

      items.map do |item|
        unless item.is_a?(Hash)
          raise AdapterError, "Invalid Microsoft finding"
        end

        observation(
          identity: item["device_fqdn"],
          reference: reference(
            "MICROSOFT", item["finding_id"]
          ),
          title: item["title"],
          description: item["description"],
          remediation: item["remediation"],
          cvss: item["cvss_score"],
          evidence: item["evidence"],
          metadata: {
            provider: "Microsoft",
            finding_id: item["finding_id"],
            cve: item["cve"],
            product: item["product"]
          }
        )
      end
    end

    def consolidate(rows)
      grouped = rows.group_by do |row|
        [
          row.fetch(:identity_type),
          row.fetch(:asset_identity),
          row.fetch(:vulnerability_reference)
        ]
      end

      grouped.values.map do |entries|
        first = entries.first.dup

        first[:cvss_score] = entries
          .filter_map { |entry| entry[:cvss_score] }.max

        first[:evidence] = text(
          entries.map { |entry| entry[:evidence] }
            .uniq.join("\n\n--- Additional exposure ---\n\n")
        )

        first[:adapter_metadata] = {
          occurrence_count: entries.length,
          source_occurrences: entries.map do |entry|
            entry[:adapter_metadata]
          end
        }

        first
      end
    end
  end
end
