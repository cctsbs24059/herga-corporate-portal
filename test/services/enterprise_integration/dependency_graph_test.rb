require "test_helper"

class EnterpriseIntegrationDependencyGraphTest <
  ActiveSupport::TestCase
  def assess(edges, **options)
    EnterpriseIntegration::DependencyGraph.call(
      root_id: 1,
      edges: edges.map do |provider, dependent|
        {
          provider_id: provider,
          dependent_id: dependent
        }
      end,
      **options
    )
  end

  test "empty graph has no exposed candidates" do
    result = assess([])

    assert_equal 0, result[:candidate_count]
    refute result[:truncated]
    refute result[:cycle_detected]
  end

  test "direct dependency is resolved" do
    result = assess([ [ 1, 2 ] ])

    assert_equal 1, result[:direct_count]
    assert_equal [ 1, 2 ],
      result[:affected_candidates].first[:path]
  end

  test "transitive dependency is resolved" do
    result = assess([ [ 1, 2 ], [ 2, 3 ] ])

    assert_equal 1, result[:direct_count]
    assert_equal 1, result[:indirect_count]
    assert_equal [ 1, 2, 3 ],
      result[:affected_candidates].last[:path]
  end

  test "dependency direction is not reversed" do
    result = assess([ [ 2, 1 ] ])

    assert_equal 0, result[:candidate_count]
  end

  test "cycles terminate without duplicating root" do
    result = assess([ [ 1, 2 ], [ 2, 3 ], [ 3, 1 ] ])

    assert result[:cycle_detected]
    assert_equal 2, result[:candidate_count]
  end

  test "convergent paths are not classified as cycles" do
    result = assess([
      [ 1, 2 ], [ 1, 3 ], [ 2, 4 ], [ 3, 4 ]
    ])

    refute result[:cycle_detected]
    assert_equal 3, result[:candidate_count]
  end

  test "duplicate edges are deduplicated" do
    result = assess([ [ 1, 2 ], [ 1, 2 ] ])

    assert_equal 1, result[:candidate_count]
  end

  test "depth limit is enforced" do
    result = assess(
      [ [ 1, 2 ], [ 2, 3 ] ],
      max_depth: 1
    )

    assert result[:truncated]
    assert_equal 1, result[:candidate_count]
  end

  test "node limit is enforced" do
    result = assess(
      [ [ 1, 2 ], [ 1, 3 ], [ 1, 4 ] ],
      max_nodes: 2
    )

    assert result[:truncated]
    assert_equal 1, result[:candidate_count]
  end

  test "self reference is identified as a cycle" do
    result = assess([ [ 1, 1 ] ])

    assert result[:cycle_detected]
    assert_equal 0, result[:candidate_count]
  end

  test "invalid endpoint is rejected" do
    assert_raises(ArgumentError) do
      assess([ [ 1, -2 ] ])
    end
  end

  test "invalid traversal limits are rejected" do
    assert_raises(ArgumentError) do
      assess([], max_depth: 100)
    end
  end

  test "shortest exposure path is retained" do
    result = assess([
      [ 1, 2 ], [ 2, 3 ], [ 1, 3 ]
    ])

    node = result[:affected_candidates].find do |entry|
      entry[:configuration_item_id] == 3
    end

    assert_equal 1, node[:depth]
    assert_equal [ 1, 3 ], node[:path]
  end
end
