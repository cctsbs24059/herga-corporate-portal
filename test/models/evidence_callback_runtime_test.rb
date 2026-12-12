require "test_helper"

class EvidenceCallbackRuntimeTest < ActiveSupport::TestCase

  self.use_transactional_tests = true

  MODELS = [
    CmdbLifecycleEvent,
    CmdbReconciliationEvent
  ].freeze

  test "candidate models register append-only callbacks" do

    MODELS.each do |model|

      assert model._update_callbacks.any? { |callback|
        callback.kind == :before &&
          callback.filter == :prevent_modification
      }, "#{model.name}: update callback absent"

      assert model._destroy_callbacks.any? { |callback|
        callback.kind == :before &&
          callback.filter == :prevent_modification
      }, "#{model.name}: destroy callback absent"

    end
  end

  test "candidate update callbacks reject modification" do

    MODELS.each do |model|

      record = model.new

      error = assert_raises(
        ActiveRecord::ReadOnlyRecord
      ) do

        record.run_callbacks(:update) do
          flunk "#{model.name}: update callback allowed mutation"
        end

      end

      assert_match(/append-only/i, error.message)

    end
  end

  test "candidate destroy callbacks reject deletion" do

    MODELS.each do |model|

      record = model.new

      error = assert_raises(
        ActiveRecord::ReadOnlyRecord
      ) do

        record.run_callbacks(:destroy) do
          flunk "#{model.name}: destroy callback allowed mutation"
        end

      end

      assert_match(/append-only/i, error.message)

    end
  end
end
