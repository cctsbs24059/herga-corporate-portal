require "minitest/autorun"
require "ostruct"
require "active_support/all"

require_relative "../../../app/services/cmdb/technical_evidence_engine"
require_relative "../../../app/services/cmdb/resource_lifecycle_policy"

class TechnicalEvidenceEngineTest < Minitest::Test
  Engine = Cmdb::TechnicalEvidenceEngine

  def test_all_supported_types_have_adapters
    assert_equal(
      Cmdb::ResourceLifecyclePolicy::SUPPORTED_SOURCE_TYPES.keys.sort,
      Engine::ADAPTERS.keys.sort
    )
  end

  def test_running_service
    record = OpenStruct.new(
      status: "Running",
      metadata: { "state" => "Running" },
      last_observed_at: Time.current,
      last_discovery_run_id: 1
    )

    result = Engine::ServiceAdapter.new.call(record)

    assert result[:resource_state_verified]
    refute result[:collection_successful]
  end

  def test_installed_service_is_not_running
    record = OpenStruct.new(
      status: "Installed",
      metadata: { "installed" => true }
    )

    refute Engine::ServiceAdapter.new.call(record)[:resource_state_verified]
  end

  def test_stopped_service
    record = OpenStruct.new(
      status: "Stopped",
      metadata: { "state" => "Stopped" }
    )

    refute Engine::ServiceAdapter.new.call(record)[:resource_state_verified]
  end

  def test_conflicting_service_state
    record = OpenStruct.new(
      status: "Running",
      metadata: { "state" => "Stopped" }
    )

    assert Engine::ServiceAdapter.new.call(record)[:conflicting_evidence]
  end

  def test_running_virtual_machine
    record = OpenStruct.new(
      resource_type: "VirtualMachine",
      properties: { "state" => "Running" }
    )

    assert Engine::TopologyAdapter.new.call(record)[:resource_state_verified]
  end

  def test_stopped_virtual_machine
    record = OpenStruct.new(
      resource_type: "VirtualMachine",
      properties: { "state" => "Off" }
    )

    refute Engine::TopologyAdapter.new.call(record)[:resource_state_verified]
  end

  def test_unsupported_topology_state_is_not_verified
    record = OpenStruct.new(
      resource_type: "VirtualSwitch",
      properties: {}
    )

    refute Engine::TopologyAdapter.new.call(record)[:resource_state_verified]
  end

  def test_directory_observation_conflict
    record = OpenStruct.new(
      status: "Active",
      discovery_status: "Successful",
      last_discovered_at: Time.current,
      last_successful_discovery_at: 1.day.ago
    )

    assert Engine::DirectoryAdapter.new.call(record)[:conflicting_evidence]
  end

  def test_fresh_record_without_provenance_cannot_be_eligible
    result = Cmdb::ResourceLifecyclePolicy.assess(
      lifecycle_status: "Unknown",
      source_identity_verified: true,
      source_record_type: "InfrastructureServiceInstance",
      evidence: {
        kind: "ServiceObservation",
        provenance_verified: false,
        resource_identity_verified: true,
        collection_successful: true,
        resource_state_verified: true,
        conflicting_evidence: false,
        source_sha256: nil,
        observed_at: Time.current
      }
    )

    refute result[:technical_evidence_eligible]
    assert_includes result[:blockers], "EvidenceProvenanceUnverified"
    assert_includes result[:blockers], "EvidenceDigestInvalid"
    refute result[:automatic_activation_authorised]
  end
end
