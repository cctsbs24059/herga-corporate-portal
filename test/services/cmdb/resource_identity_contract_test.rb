require "minitest/autorun"
require "active_support/all"

require_relative "../../../app/services/cmdb/resource_identity_contract"
require_relative "../../../app/services/cmdb/smb_provider_identity"
require_relative "../../../app/services/cmdb/resource_evidence_gate"

class ResourceIdentityContractTest < Minitest::Test
  Contract = Cmdb::ResourceIdentityContract
  Smb = Cmdb::SmbProviderIdentity
  Gate = Cmdb::ResourceEvidenceGate

  def test_all_resource_categories
    expected = %w[
      DirectoryForest
      DirectoryDomain
      InfrastructureServiceInstance
      DNSZone
      DNSForwarderConfiguration
      SMBShare
      DFSNamespace
      DFSFolder
      DFSFolderTarget
      DFSReplicationMembership
      IISApplicationPool
      IISWebsite
      IISBinding
      SQLServerInstance
      CertificateAuthority
      NetworkPolicyServer
      VirtualMachine
      VirtualDisk
      VirtualNetworkAdapter
      VirtualSwitch
      HostVolume
    ]

    assert_equal 21, expected.size
    assert_equal 21, Contract::IDENTITY_FIELDS.size

    assert_equal expected.sort,
      Contract::IDENTITY_FIELDS.keys.sort
  end

  def test_all_identity_contracts
    Contract::IDENTITY_FIELDS.each do |type, fields|
      attributes = fields.to_h do |field|
        [ field, "test-#{field}" ]
      end

      result = Contract.compare(
        resource_type: type,
        expected: attributes,
        observed: attributes.transform_values(&:upcase)
      )

      assert result[:resource_identity_verified], type
      refute result[:technical_lifecycle_verified], type
      refute result[:automatic_activation_authorised], type
    end
  end

  def test_incomplete_identity
    result = Contract.compare(
      resource_type: "DNSZone",
      expected: { host: "server", external_id: "zone" },
      observed: { external_id: "zone" }
    )

    refute result[:resource_identity_verified]
  end

  def test_host_mismatch
    result = Contract.compare(
      resource_type: "VirtualMachine",
      expected: { host: "a", resource_key: "vm1" },
      observed: { host: "b", resource_key: "vm1" }
    )

    assert_equal "ResourceIdentityMismatch",
      result[:classification]
  end

  def test_unknown_resource_type
    assert_nil Contract.identity(
      resource_type: "Unsupported",
      attributes: {}
    )
  end

  def test_virtual_disk_key
    assert_equal "vm1/ide/0/1",
      Contract.virtual_disk_key(
        vm_id: "VM1",
        controller_type: "IDE",
        controller_number: 0,
        controller_location: 1
      )
  end

  def test_invalid_disk_position
    assert_nil Contract.virtual_disk_key(
      vm_id: "VM1",
      controller_type: "IDE",
      controller_number: -1,
      controller_location: 1
    )
  end

  def test_virtual_adapter_key
    assert_equal "vm1/microsoft:adapter1",
      Contract.virtual_adapter_key(
        vm_id: "VM1",
        adapter_id: "Microsoft:Adapter1"
      )
  end

  def smb_identity
    {
      host: "server.herga.net",
      name: "DATA",
      path: "D:\\Data",
      scope_name: "*"
    }
  end

  def test_smb_exact_match
    result = Smb.assess(
      expected: smb_identity,
      observed: smb_identity
    )

    assert result[:resource_identity_verified]
    refute result[:operational_health_verified]
  end

  def test_smb_missing_scope
    result = Smb.assess(
      expected: smb_identity,
      observed: smb_identity.except(:scope_name)
    )

    assert_equal "NameAndPathCandidate",
      result[:classification]

    refute result[:resource_identity_verified]
  end

  def test_smb_wrong_scope
    result = Smb.assess(
      expected: smb_identity,
      observed: smb_identity.merge(scope_name: "cluster")
    )

    assert_equal "ShareScopeMismatch",
      result[:classification]

    refute result[:resource_identity_verified]
  end

  def test_smb_wrong_host
    result = Smb.assess(
      expected: smb_identity,
      observed: smb_identity.merge(host: "other")
    )

    refute result[:resource_identity_verified]
  end

  def test_smb_name_only
    result = Smb.assess(
      expected: smb_identity,
      observed: smb_identity.except(:path, :scope_name)
    )

    assert_equal "NameOnlyCandidate",
      result[:classification]
  end

  def valid_evidence
    {
      provenance_verified: true,
      resource_identity_verified: true,
      collection_successful: true,
      resource_state_verified: true,
      conflicting_evidence: false,
      source_sha256: "a" * 64,
      observed_at: Time.current - 30.seconds
    }
  end

  def test_positive_review_gate
    result = Gate.assess(evidence: valid_evidence)

    assert result[:eligible_for_administrative_review]
    refute result[:automatic_activation_authorised]
    refute result[:automatic_dependency_approval_authorised]
  end

  def test_missing_provenance
    result = Gate.assess(
      evidence: valid_evidence.merge(
        provenance_verified: false
      )
    )

    refute result[:eligible_for_administrative_review]

    assert_includes result[:blockers],
      "EvidenceProvenanceUnverified"
  end

  def test_stale_evidence
    result = Gate.assess(
      evidence: valid_evidence.merge(
        observed_at: Time.current - 1.hour
      )
    )

    assert_includes result[:blockers], "EvidenceStale"
  end

  def test_future_evidence
    result = Gate.assess(
      evidence: valid_evidence.merge(
        observed_at: Time.current + 1.hour
      )
    )

    assert_includes result[:blockers], "FutureDatedEvidence"
  end

  def test_conflicting_evidence
    result = Gate.assess(
      evidence: valid_evidence.merge(
        conflicting_evidence: true
      )
    )

    assert_includes result[:blockers], "ConflictingEvidence"
  end

  def test_invalid_digest
    result = Gate.assess(
      evidence: valid_evidence.merge(
        source_sha256: "invalid"
      )
    )

    assert_includes result[:blockers], "InvalidEvidenceDigest"
  end

  def test_missing_evidence
    result = Gate.assess(evidence: nil)

    refute result[:eligible_for_administrative_review]
  end
end
