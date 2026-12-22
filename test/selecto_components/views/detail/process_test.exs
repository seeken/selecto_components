defmodule SelectoComponents.Views.Detail.ProcessTest do
  use ExUnit.Case, async: true

  alias SelectoComponents.Views.Detail.Process

  defp selecto do
    domain = %{
      name: "DetailProcessTest",
      source: %{
        source_table: "workspaces",
        primary_key: :id,
        fields: [:id, :name, :purpose],
        redact_fields: [],
        columns: %{
          id: %{type: :integer},
          name: %{type: :string},
          purpose: %{type: :string}
        },
        associations: %{}
      },
      schemas: %{},
      joins: %{},
      detail_actions: %{
        workspace_snapshot: %{
          name: "Workspace Snapshot",
          type: :modal,
          required_fields: [:id, :name, :purpose],
          payload: %{}
        }
      }
    }

    Selecto.configure!(domain, nil)
  end

  test "appends hidden required row action fields to the query selection" do
    params = %{
      "view_mode" => "detail",
      "row_click_action" => "workspace_snapshot",
      "selected" => %{
        "k0" => %{"field" => "id", "index" => "0", "uuid" => "id-col", "alias" => ""},
        "k1" => %{"field" => "name", "index" => "1", "uuid" => "name-col", "alias" => ""}
      }
    }

    columns = Selecto.columns(selecto())

    {view_set, view_meta} = Process.view(%{}, params, columns, [], selecto())

    assert Enum.map(view_set.columns, & &1["field"]) == ["id", "name"]
    assert Enum.map(view_set.row_action_query_columns, & &1["field"]) == ["id", "name", "purpose"]

    hidden_column = Enum.find(view_set.row_action_query_columns, &(&1["field"] == "purpose"))

    assert hidden_column["hidden"] == true
    assert hidden_column["row_action_required"] == true
    assert length(view_set.selected) == 3
    assert view_meta.row_click_action == "workspace_snapshot"
  end

  test "malformed paging and sort indexes fall back without raising" do
    params = %{
      "view_mode" => "detail",
      "detail_page" => "not-a-page",
      "selected" => %{
        "k0" => %{"field" => "id", "index" => "bad", "uuid" => "id-col", "alias" => ""}
      },
      "order_by" => %{
        "k0" => %{"field" => "id", "index" => "bad", "uuid" => "order-id", "dir" => "desc"}
      }
    }

    {view_set, view_meta} = Process.view(%{}, params, Selecto.columns(selecto()), [], selecto())

    assert view_meta.page == 0
    assert view_set.order_by == [{:desc, "id"}]
  end

  test "bulk action eligibility is selected even without a row-click action" do
    domain =
      selecto().domain
      |> update_in([:source, :fields], &(&1 ++ [:eligible]))
      |> put_in([:source, :columns, :eligible], %{type: :boolean, internal: true})
      |> Map.put(:actions, %{archive: %{scope: :bulk, selection: %{eligibility_field: :eligible}}})

    query = Selecto.configure!(domain, nil)

    params = %{
      "selected" => %{
        "k0" => %{"field" => "id", "index" => "0", "uuid" => "id-col", "alias" => ""}
      }
    }

    {view_set, _} = Process.view(%{}, params, Selecto.columns(query), [], query)
    assert Enum.map(view_set.columns, & &1["field"]) == ["id"]

    assert Enum.any?(
             view_set.row_action_query_columns,
             &(&1["field"] == "eligible" && &1["hidden"])
           )
  end

  test "unknown sort fields are excluded from the generated query set" do
    params = %{
      "selected" => %{
        "k0" => %{"field" => "id", "index" => "0", "uuid" => "id-col", "alias" => ""}
      },
      "order_by" => %{
        "k0" => %{"field" => "not_a_column", "index" => "0", "dir" => "desc"},
        "k1" => %{"field" => "name", "index" => "1", "dir" => "asc"}
      }
    }

    {view_set, _view_meta} =
      Process.view(%{}, params, Selecto.columns(selecto()), [], selecto())

    assert view_set.order_by == ["name"]
  end
end
