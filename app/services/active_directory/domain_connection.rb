
# frozen_string_literal: true

require "net/ldap"
require "openssl"
require "resolv"
require "timeout"

module ActiveDirectory
  class DomainConnection
    LDAP_PORT = 636
    CONNECT_TIMEOUT = 5
    DNS_TIMEOUT = 5
    OPERATION_TIMEOUT = 30
    MAX_ENDPOINTS = 12

    DNS_NAME_PATTERN =
      /\A(?=.{1,253}\z)(?:[a-z0-9](?:[a-z0-9-]{0,61}[a-z0-9])?\.)+[a-z0-9](?:[a-z0-9-]{0,61}[a-z0-9])?\z/i

    class ConnectionError < StandardError; end
    class ConfigurationError < ConnectionError; end
    class ResolutionError < ConnectionError; end
    class BindError < ConnectionError; end
    class NamingContextError < ConnectionError; end
    class SearchError < ConnectionError; end

    Endpoint = Struct.new(
      :hostname,
      :port,
      :priority,
      :weight,
      keyword_init: true
    )

    attr_reader :domain_name, :base_dn

    def initialize(
      domain:,
      resolver: nil,
      ldap_factory: nil
    )
      unless domain.is_a?(DirectoryDomain) && domain.persisted?
        raise ConfigurationError,
              "A registered directory domain is required"
      end

      @domain = domain

      @domain_name =
        domain.dns_name.to_s.strip.downcase

      unless DNS_NAME_PATTERN.match?(@domain_name)
        raise ConfigurationError,
              "Invalid directory domain DNS name"
      end

      @base_dn = @domain_name
        .split(".")
        .map { |label| "DC=#{label}" }
        .join(",")

      @resolver = resolver

      @ldap_factory =
        ldap_factory || ->(options) { Net::LDAP.new(options) }
    end

    # --------------------------------------------------------
    # DISCOVERY ELIGIBILITY
    # --------------------------------------------------------

    def discovery_ready?
      @domain.reload.discovery_ready?
    end

    # --------------------------------------------------------
    # DOMAIN CONTROLLER ENDPOINT RESOLUTION
    # --------------------------------------------------------

    def endpoints
      records = resolve_srv_records

      candidates = records.filter_map do |record|
        hostname = record.target.to_s
          .sub(/\.\z/, "")
          .downcase

        next unless DNS_NAME_PATTERN.match?(hostname)

        next unless hostname.end_with?(
          ".#{domain_name}"
        )

        next unless record.port.to_i == 389

        Endpoint.new(
          hostname: hostname,
          port: LDAP_PORT,
          priority: record.priority.to_i,
          weight: record.weight.to_i
        ).freeze
      end

      candidates = candidates
        .sort_by do |endpoint|
          [
            endpoint.priority,
            -endpoint.weight,
            endpoint.hostname
          ]
        end
        .uniq(&:hostname)
        .first(MAX_ENDPOINTS)

      if candidates.empty?
        raise ResolutionError,
              "No eligible domain controllers found"
      end

      candidates.freeze
    end

    # --------------------------------------------------------
    # CONNECTION VERIFICATION
    # --------------------------------------------------------

    def verify!
      execute do |_session, endpoint|
        {
          domain: domain_name,
          hostname: endpoint.hostname,
          port: endpoint.port,
          naming_context: base_dn,
          encrypted: true
        }.freeze
      end
    end

    # --------------------------------------------------------
    # READ-ONLY DIRECTORY SEARCH
    # --------------------------------------------------------

    def search(
      filter:,
      attributes:,
      base: base_dn,
      scope: Net::LDAP::SearchScope_WholeSubtree,
      size: 0
    )
      unless filter.is_a?(Net::LDAP::Filter)
        raise ConfigurationError,
              "An LDAP filter is required"
      end

      unless attributes.is_a?(Array) &&
             attributes.any? &&
             attributes.all? do |attribute|
               attribute.is_a?(String) &&
                 attribute.match?(/\A[a-zA-Z][a-zA-Z0-9-]*\z/)
             end

        raise ConfigurationError,
              "Invalid LDAP search attributes"
      end

      unless valid_search_base?(base)
        raise ConfigurationError,
              "Search base is outside the registered domain"
      end

      unless [
        Net::LDAP::SearchScope_BaseObject,
        Net::LDAP::SearchScope_SingleLevel,
        Net::LDAP::SearchScope_WholeSubtree
      ].include?(scope)
        raise ConfigurationError,
              "Invalid LDAP search scope"
      end

      unless size.is_a?(Integer) && size >= 0
        raise ConfigurationError,
              "Invalid LDAP search size"
      end

      execute do |session, _endpoint|
        entries = session.search(
          base: base,
          filter: filter,
          attributes: attributes,
          scope: scope,
          size: size,
          time: OPERATION_TIMEOUT
        )

        result = session.get_operation_result

        unless entries.is_a?(Array) &&
               result &&
               result.code == 0

          raise SearchError,
                "Domain directory search unsuccessful"
        end

        entries
      end
    end

    private

    # --------------------------------------------------------
    # DNS SRV LOOKUP
    # --------------------------------------------------------

    def resolve_srv_records
      query =
        "_ldap._tcp.dc._msdcs.#{domain_name}"

      Timeout.timeout(DNS_TIMEOUT) do
        if @resolver
          @resolver.getresources(
            query,
            Resolv::DNS::Resource::IN::SRV
          )
        else
          Resolv::DNS.open do |dns|
            dns.timeouts = DNS_TIMEOUT

            dns.getresources(
              query,
              Resolv::DNS::Resource::IN::SRV
            )
          end
        end
      end

    rescue Timeout::Error,
           Resolv::ResolvError,
           IOError,
           SystemCallError

      raise ResolutionError,
            "Domain controller DNS resolution failed"
    end

    # --------------------------------------------------------
    # SERVICE ACCOUNT CONFIGURATION
    # --------------------------------------------------------

    def credentials
      username =
        ENV["HERGA_AD_SERVICE_USER"].to_s.strip

      password =
        ENV["HERGA_AD_SERVICE_PASSWORD"].to_s

      if username.empty? || password.empty?
        raise ConfigurationError,
              "Directory service credentials are unavailable"
      end

      {
        username: username,
        password: password
      }
    end

    # --------------------------------------------------------
    # SECURE LDAP CONNECTION OPTIONS
    # --------------------------------------------------------

    def connection_options(endpoint, credentials)
      {
        host: endpoint.hostname,
        port: endpoint.port,

        connect_timeout: CONNECT_TIMEOUT,

        encryption: {
          method: :simple_tls,

          tls_options: {
            verify_mode: OpenSSL::SSL::VERIFY_PEER,
            verify_hostname: true
          }
        },

        auth: {
          method: :simple,
          username: credentials.fetch(:username),
          password: credentials.fetch(:password)
        }
      }
    end

    # --------------------------------------------------------
    # CONNECTION EXECUTION AND FAILOVER
    # --------------------------------------------------------

    def execute
      unless discovery_ready?
        raise ConfigurationError,
              "Directory discovery is not enabled"
      end

      account = credentials
      candidates = endpoints

      candidates.each do |endpoint|
        begin
          return Timeout.timeout(OPERATION_TIMEOUT) do
            ldap = @ldap_factory.call(
              connection_options(endpoint, account)
            )

            ldap.open do |session|
              result = session.get_operation_result

              unless result && result.code == 0
                raise BindError,
                      "Directory service bind rejected"
              end

              verify_naming_context!(session)

              yield session, endpoint
            end
          end

        rescue BindError
          # Do not repeatedly submit rejected credentials.
          raise

        rescue NamingContextError,
               SearchError,
               Net::LDAP::Error,
               OpenSSL::SSL::SSLError,
               Timeout::Error,
               SocketError,
               IOError,
               SystemCallError => error

          Rails.logger.warn(
            "Directory connection attempt failed: " \
            "#{error.class.name}"
          )
        end
      end

      raise ConnectionError,
            "No eligible domain controller completed the operation"
    end

    # --------------------------------------------------------
    # ROOTDSE NAMING CONTEXT VERIFICATION
    # --------------------------------------------------------

    def verify_naming_context!(session)
      entries = session.search(
        base: "",
        scope: Net::LDAP::SearchScope_BaseObject,
        filter: Net::LDAP::Filter.present("objectClass"),
        attributes: %w[defaultNamingContext],
        size: 1,
        time: CONNECT_TIMEOUT
      )

      result = session.get_operation_result

      unless result &&
             result.code == 0 &&
             entries.is_a?(Array) &&
             entries.length == 1

        raise NamingContextError,
              "Domain naming context could not be verified"
      end

      actual = Array(
        entries.first[:defaultnamingcontext]
      ).first.to_s

      unless actual.casecmp?(base_dn)
        raise NamingContextError,
              "Domain controller naming context mismatch"
      end

      true
    end

    # --------------------------------------------------------
    # SEARCH BOUNDARY VALIDATION
    # --------------------------------------------------------

    def valid_search_base?(value)
      # Initially restrict callers to the domain naming
      # context itself. Subtree searches remain supported.
      #
      # Arbitrary distinguished-name search bases are
      # deliberately excluded until DN parsing and
      # configuration-partition access are implemented.

      value.is_a?(String) &&
        value.casecmp?(base_dn)
    end
  end
end
