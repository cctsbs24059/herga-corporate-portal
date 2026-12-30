# frozen_string_literal: true

module ActiveDirectory
  class ComputerClassification
    ACCOUNT_DISABLED = 0x0002
    SERVER_TRUST_ACCOUNT = 0x2000
    WORKSTATION_TRUST_ACCOUNT = 0x1000

    def initialize(operating_system:, user_account_control:)
      @operating_system = operating_system.to_s.strip
      @flags = user_account_control

      unless @flags.is_a?(Integer) &&
             @flags.between?(0, 4_294_967_295)
        raise ArgumentError, "Invalid computer account control"
      end
    end

    def call
      {
        asset_type: asset_type,
        ad_enabled: (@flags & ACCOUNT_DISABLED).zero?,
        domain_controller: domain_controller?,
        workstation_trust_account:
          (@flags & WORKSTATION_TRUST_ACCOUNT).positive?
      }.freeze
    end

    private

    def domain_controller?
      (@flags & SERVER_TRUST_ACCOUNT).positive?
    end

    def asset_type
      os = @operating_system.downcase

      return "Windows Server" if domain_controller?

      if os.match?(/\bwindows\b/)
        return "Windows Server" if os.match?(/\bserver\b/)

        return "Windows Workstation"
      end

      if os.match?(/\b(?:macos|mac os|os x|darwin)\b/)
        return "macOS Workstation"
      end

      if os.match?(/\b(?:linux|ubuntu|debian|fedora|centos|rhel|suse|rocky|almalinux|red hat|pc-linux-gnu)\b/)
        return "Linux Server" if os.match?(/\bserver\b/)

        return "Linux Workstation" if os.match?(/\b(?:desktop|workstation)\b/)
      end

      "Unclassified Computer"
    end
  end
end
