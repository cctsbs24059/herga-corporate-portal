# frozen_string_literal: true

module SecurityAudit
  class Access
    def self.sources(admin:)
      sources = {}
      if yield(:directory_read) && yield(:directory_audit_read)
        sources["directory"] = "Directory configuration"
      end
      if admin && yield(:governance_read) && yield(:governance_evidence_read)
        sources["retention"] = "Notification retention"
        sources["hold"] = "Legal holds"
      end
      sources.freeze
    end
  end
end
