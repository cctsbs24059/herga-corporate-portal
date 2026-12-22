require "test_helper"

module EnterpriseIntegration
  class WorkflowIntelligenceTest < ActiveSupport::TestCase
    test "workflow populations reconcile with registered models" do
      result = WorkflowIntelligence.call
      assert_equal ItsmTicket.count, result.dig(:totals, :tickets)
      assert_equal ItsmIncident.count, result.dig(:totals, :incidents)
      assert_equal ItsmProblem.count, result.dig(:totals, :problems)
      assert_equal ChangeRequest.count, result.dig(:totals, :changes)
    end

    test "workflow intelligence does not mutate ticket populations" do
      models = [
        ItsmTicket, ItsmIncident, ItsmProblem,
        ChangeRequest, ChangeTicketLink, ItsmTicketEvent
      ]
      before = models.to_h { |model| [ model.name, model.count ] }
      result = WorkflowIntelligence.call
      after = models.to_h { |model| [ model.name, model.count ] }

      assert_equal before, after
      assert result[:read_only]
    end

    test "all automated workflow actions remain disabled" do
      result = WorkflowIntelligence.call

      %i[
        automatic_incident_creation
        automatic_problem_creation
        automatic_change_creation
        automatic_priority_assignment
        automatic_closure
      ].each do |key|
        assert_equal false, result.fetch(key)
      end
    end

    test "invalid investigation record is rejected" do
      assert_raises(ArgumentError) do
        WorkflowIntelligence.new.investigate(Object.new)
      end
    end

    test "sample populations remain bounded" do
      result = WorkflowIntelligence.call
      %i[incidents changes recurrence_candidates].each do |key|
        assert_operator result.fetch(key).size,
                        :<=, WorkflowIntelligence::SAMPLE_LIMIT
      end
    end

    test "dashboard exposes workflow intelligence" do
      result = Dashboard.call.fetch(:workflow_intelligence)
      assert result[:read_only]
      assert_equal WorkflowPolicy::VERSION, result[:policy_version]
    end
  end
end
