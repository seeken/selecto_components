defmodule SelectoComponents.Filter.LookupOptionsTest do
  use ExUnit.Case, async: true

  import ExUnit.CaptureLog
  import Phoenix.LiveViewTest

  alias SelectoComponents.Filter.LookupOptions
  alias SelectoComponents.Filter.MultiSelectFilter
  alias SelectoComponents.Form.FilterRendering

  defmodule RecordingAdapter do
    @behaviour Selecto.DB.Adapter

    defdelegate name, to: SelectoComponents.TestAdapter
    defdelegate placeholder(index), to: SelectoComponents.TestAdapter
    defdelegate quote_identifier(name), to: SelectoComponents.TestAdapter
    defdelegate supports?(feature), to: SelectoComponents.TestAdapter
    defdelegate capability(feature), to: SelectoComponents.TestAdapter
    defdelegate type_family(type), to: SelectoComponents.TestAdapter

    def connect(connection), do: {:ok, connection}
    def execute(test_pid, query, params, _opts), do: record(test_pid, query, params)
    def execute_raw(test_pid, query, params), do: record(test_pid, query, params)

    defp record(test_pid, query, params) do
      send(test_pid, {:sql, IO.iodata_to_binary(query), params})
      {:ok, %{rows: [[1, "Tools"]], columns: ["id", "name"]}}
    end
  end

  @config %{source_table: "categories", id_field: :id, display_field: :name}
  @options [%{id: "1", name: "Tools"}]

  test "options are read through the tenant and host filters" do
    scoped = selecto() |> Selecto.with_tenant(7) |> Selecto.filter([{"site_id", 31}])

    assert FilterRendering.join_mode_options(scoped, @config, 5) == @options
    assert_received {:sql, sql, params}

    [_select, where] = String.split(sql, ~r/\bwhere\b/i, parts: 2)
    assert where =~ "tenant_id"
    assert where =~ "site_id"
    assert 7 in params
    assert 31 in params
    assert sql =~ ~r/join categories/i
    assert sql =~ ~r/limit 5/i
  end

  test "each kind of host scope is enough to scope the options" do
    for scoped <- [
          Selecto.with_tenant(selecto(), 7),
          Selecto.filter(selecto(), [{"site_id", 31}]),
          Selecto.Tenant.require_tenant_filter(selecto(), {"site_id", 31})
        ] do
      assert LookupOptions.list(scoped, @config, 5) == @options
      assert_received {:sql, sql, _params}
      assert sql =~ "products"
      assert sql =~ ~r/\bwhere\b.*(tenant_id|site_id)/is
    end
  end

  test "no options when the scope cannot be applied" do
    scoped = Selecto.with_tenant(selecto(), 7)

    for config <- [
          Map.put(@config, :query_where, "active = true"),
          %{@config | source_table: "unjoined"},
          %{@config | display_field: :missing},
          Map.put(@config, :colid, "other.id")
        ] do
      assert capture_log(fn -> assert LookupOptions.list(scoped, config, 5) == [] end) =~
               "No options"
    end

    structural = put_in(selecto().set[:retarget_state], %{target: :categories})
    capture_log(fn -> assert LookupOptions.list(structural, @config, 5) == [] end)

    refute_received {:sql, _sql, _params}
  end

  test "an unscoped page lists the whole lookup table" do
    config = Map.merge(@config, %{query_where: "active = $2", query_params: [true]})

    assert LookupOptions.list(selecto(), config, 5) == @options
    assert_received {:sql, sql, [5, true]}
    assert sql =~ ~s(FROM "categories")
    assert sql =~ "AND active = $2"
  end

  test "the multi-select filter component reads scoped options" do
    html =
      render_component(MultiSelectFilter,
        id: "multi",
        field: "category.id",
        field_config: %{id_field: :id, display_field: :name, join_mode: :lookup},
        value: "",
        selecto: Selecto.with_tenant(selecto(), 7),
        uuid: "f1"
      )

    assert html =~ "Tools"
    assert_received {:sql, sql, params}
    assert sql =~ ~r/\bwhere\b.*tenant_id/is
    assert 7 in params
    refute_received {:sql, _sql, _params}
  end

  defp selecto do
    category_columns = %{
      id: %{type: :integer, join_mode: :lookup, id_field: :id, display_field: :name},
      name: %{type: :string}
    }

    domain = %{
      name: "Lookup",
      source: %{
        source_table: "products",
        primary_key: :id,
        tenant_field: :tenant_id,
        fields: [:id, :tenant_id, :site_id, :category_id],
        redact_fields: [],
        columns: %{
          id: %{type: :integer},
          tenant_id: %{type: :integer},
          site_id: %{type: :integer},
          category_id: %{type: :integer}
        },
        associations: %{
          category: %{
            field: :category,
            queryable: :category,
            owner_key: :category_id,
            related_key: :id
          }
        }
      },
      schemas: %{
        category: %{
          source_table: "categories",
          primary_key: :id,
          fields: [:id, :name],
          redact_fields: [],
          columns: category_columns,
          associations: %{}
        }
      },
      joins: %{category: %{name: "Category", type: :left}}
    }

    Selecto.configure!(domain, self(), adapter: RecordingAdapter, validate: false)
  end
end
