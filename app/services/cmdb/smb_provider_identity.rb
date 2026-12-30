module Cmdb
  class SmbProviderIdentity
    def self.assess(expected:, observed:)
      expected = expected.transform_keys(&:to_s)
      observed = observed.transform_keys(&:to_s)

      normalise = ResourceIdentityContract.method(:normalise)

      same_host =
        normalise.call(expected["host"]).present? &&
        normalise.call(expected["host"]) ==
          normalise.call(observed["host"])

      same_name =
        normalise.call(expected["name"]).present? &&
        normalise.call(expected["name"]) ==
          normalise.call(observed["name"])

      same_path =
        normalise.call(expected["path"]).present? &&
        normalise.call(expected["path"]) ==
          normalise.call(observed["path"])

      scope_verified =
        normalise.call(expected["scope_name"]).present? &&
        normalise.call(expected["scope_name"]) ==
          normalise.call(observed["scope_name"])

      classification =
        if !same_host
          "HostIdentityMismatch"
        elsif !same_name
          "ShareIdentityMismatch"
        elsif scope_verified && same_path
          "ScopedNameAndPathMatch"
        elsif observed["scope_name"].present? && !scope_verified
          "ShareScopeMismatch"
        elsif same_path
          "NameAndPathCandidate"
        else
          "NameOnlyCandidate"
        end

      {
        classification: classification,
        host_verified: same_host,
        share_name_verified: same_name,
        path_verified: same_path,
        scope_verified: scope_verified,
        resource_identity_verified:
          classification == "ScopedNameAndPathMatch",
        operational_health_verified: false,
        automatic_activation_authorised: false
      }
    end
  end
end
