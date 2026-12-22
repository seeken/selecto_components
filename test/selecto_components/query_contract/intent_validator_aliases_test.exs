defmodule SelectoComponents.QueryContract.IntentValidatorAliasesTest do
  use ExUnit.Case, async: true

  alias SelectoComponents.QueryContract.IntentValidator

  @public %{"k0" => %{"field" => "name"}}
  @secret %{"k0" => %{"field" => "salary"}}

  test "refuses one parameter given under two names with different values" do
    for {mode, executed, other} <- [
          {"detail", "selected", "select"},
          {"map", "selected", "select"},
          {"detail", "order_by", "sort"},
          {"aggregate", "aggregate", "metrics"},
          {"aggregate", "aggregate", "aggregates"},
          {"graph", "aggregate", "metrics"}
        ],
        {first, second} <- [{@public, @secret}, {@secret, @public}] do
      intent = %{"view_mode" => mode, executed => first, other => second}
      assert :conflicting_parameters in codes(intent), "#{mode}: #{executed} and #{other}"
    end
  end

  test "refuses atom- and string-keyed copies that differ" do
    assert :conflicting_parameters in codes(%{
             :selected => @public,
             "selected" => @secret,
             "view_mode" => "detail"
           })
  end

  test "accepts equal aliases and one name alone" do
    assert codes(%{"view_mode" => "detail", "selected" => @public, "select" => @public}) == []
    assert codes(%{"view_mode" => "detail", "select" => @public}) == []
    assert codes(%{"view_mode" => "detail", "selected" => @public}) == []
  end

  test "validates the graph parameters that execute" do
    metric = %{"k0" => %{"field" => "name", "format" => "count"}}
    secret_metric = %{"k0" => %{"field" => "salary", "function" => "sum"}}

    base = %{"view_mode" => "graph"}

    assert codes(Map.merge(base, %{"x_axis" => @public, "y_axis" => metric})) == []

    for extra <- [
          %{"color_by" => @secret},
          %{"series" => @secret},
          %{"x_axis" => @secret},
          %{"group_by" => @secret},
          # A list is skipped by the graph, which then runs the next parameter.
          %{"graph_group_by" => [], "group_by" => @secret},
          %{"graph_aggregate" => [], "y_axis" => secret_metric},
          %{"metrics" => metric, "y_axis" => secret_metric}
        ] do
      assert codes(Map.merge(base, extra)) != [], inspect(extra)
    end

    # The aggregate view's own state does not run in a graph.
    assert codes(
             Map.merge(base, %{
               "graph_group_by" => @public,
               "group_by" => @secret,
               "graph_aggregate" => metric,
               "aggregate" => secret_metric
             })
           ) == []
  end

  test "refuses a metric whose format computes something other than its function" do
    metric = %{"k0" => %{"field" => "name", "function" => "count", "format" => "age_buckets"}}

    assert codes(%{"view_mode" => "aggregate", "aggregate" => metric}) == [
             :ambiguous_aggregate_function
           ]
  end

  test "a saved detail triple is validated by its field, not its id" do
    for column <- [["name", "salary", %{}], {"name", "salary", %{}}] do
      assert codes(%{"view_mode" => "detail", "selected" => [column]}) == [:field_not_selectable]
    end
  end

  test "validates every field a map reads" do
    fields = ~w(geometry_field latitude_field longitude_field track_path_field popup_field
                color_field track_by track_order_field)

    for field <- fields do
      assert codes(%{"view_mode" => "map", field => "name"}) == []
      assert codes(%{"view_mode" => "map", field => ""}) == []
      assert codes(%{"view_mode" => "map", field => "salary"}) == [:field_not_selectable], field
      assert codes(%{"view_mode" => "map", field => " salary "}) == [:field_not_selectable]
      assert codes(%{"view_mode" => "map", field => "unknown"}) == [:invalid_field]
      assert codes(%{"view_mode" => "map", field => %{"a" => "b"}}) == [:invalid_field]

      for layers <- [%{"1" => %{field => "salary"}}, [%{field => "salary"}]] do
        assert codes(%{"view_mode" => "map", "map_layers" => layers}) == [:field_not_selectable]
      end
    end

    # A hidden layer can be shown again without another check.
    hidden = %{"0" => %{"popup_field" => "salary", "visible" => "false"}}
    assert codes(%{"view_mode" => "map", "map_layers" => hidden}) == [:field_not_selectable]
    assert codes(%{"view_mode" => "map", "map_layers" => ["salary"]}) != []
    assert codes(%{"view_mode" => "map", "map_layers" => "salary"}) == [:invalid_list]
  end

  defp codes(intent), do: Enum.map(IntentValidator.validate(contract(), intent).errors, & &1.code)

  defp contract do
    allowed = %{
      "id" => "name",
      "detail_selectable" => true,
      "filterable" => true,
      "sortable" => true,
      "groupable" => true,
      "aggregatable" => true,
      "aggregate_functions" => ["count"]
    }

    denied = %{"id" => "salary", "detail_selectable" => false, "aggregate_functions" => ["sum"]}

    %{
      "fields" => [allowed, denied],
      "context" => %{"view_modes" => ~w(detail aggregate graph map)}
    }
  end
end
