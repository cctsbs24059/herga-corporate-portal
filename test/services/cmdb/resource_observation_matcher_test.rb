require "minitest/autorun"
require "active_support/all"

require_relative "../../../app/services/cmdb/resource_observation_matcher"

class ResourceObservationMatcherTest < Minitest::Test
  def setup
    @matcher = Cmdb::ResourceObservationMatcher.new

    @row = {
      "source_record_type" => "InfrastructureTopologyResource",
      "resource_type" => "VirtualMachine",
      "resource_key" => "abc-123",
      "host" => "host.herga.net"
    }

    @payload = {
      "actual_host" => "host.herga.net",
      "sections" => {
        "VirtualMachines" => {
          "status" => "Successful",
          "observed_at" => Time.current.iso8601,
          "count" => 1,
          "records" => [
            {
              "id" => "ABC-123",
              "name" => "VM01",
              "state" => "Running"
            }
          ]
        }
      }
    }
  end

  def assess
    @matcher.call(row: @row, payload: @payload)
  end

  def test_exact_identity
    assert_equal "ExactResourceMatch", assess[:classification]
    assert_equal 1, assess[:matched_count]
    refute assess[:automatic_activation_authorised]
  end

  def test_wrong_host
    @payload["actual_host"] = "other.herga.net"
    assert_equal "HostIdentityMismatch", assess[:classification]
  end

  def test_missing_host
    @payload = nil
    assert_equal "HostCollectionException", assess[:classification]
  end

  def test_missing_provider
    @payload["sections"] = {}
    assert_equal "ProviderUnavailable", assess[:classification]
  end

  def test_unavailable_provider
    @payload["sections"]["VirtualMachines"]["status"] = "Unavailable"
    assert_equal "ProviderUnavailable", assess[:classification]
  end

  def test_wrong_resource_identifier
    @row["resource_key"] = "different"
    assert_equal "ResourceNotObserved", assess[:classification]
  end

  def test_ambiguous_match
    section = @payload["sections"]["VirtualMachines"]
    section["records"] << section["records"].first.dup
    section["count"] = 2

    assert_equal "AmbiguousResourceMatch", assess[:classification]
    assert_equal 2, assess[:matched_count]
  end

  def test_invalid_observation_count
    @payload["sections"]["VirtualMachines"]["count"] = 5

    assert_equal(
      "ObservationStructureInvalid",
      assess[:classification]
    )
  end

  def test_blank_identity
    @row["resource_key"] = ""
    assert_equal "ResourceNotObserved", assess[:classification]
  end

  def test_unsupported_resource
    @row["resource_type"] = "DFSFolder"
    assert_equal "ResourceAdapterPending", assess[:classification]
  end

  def test_stopped_vm_is_identity_match_not_health_approval
    @payload["sections"]["VirtualMachines"]["records"][0]["state"] = "Off"

    assert_equal "ExactResourceMatch", assess[:classification]
    refute assess[:automatic_activation_authorised]
  end

  def test_directory_name_match_is_not_exact_immutable_identity
    row = {
      "source_record_type" => "DirectoryDomain",
      "directory_kind" => "Domain",
      "directory_name" => "herga.net"
    }

    payload = {
      "directory_kind" => "Domain",
      "actual_identity" => "herga.net"
    }

    result = @matcher.call(row: row, payload: payload)

    assert_equal "DirectoryNameMatched", result[:classification]
    refute result[:automatic_activation_authorised]
  end
end
