defmodule SelectoComponents.HostScopeExportTest do
  # Exports run a persisted view later, without the page that made it. They must
  # read no more rows than that page could.
  use ExUnit.Case, async: true

  alias Phoenix.Component
  alias SelectoComponents.ExportedViews
  alias SelectoComponents.ExportedViews.Renderer
  alias SelectoComponents.Execution.Plan
  alias SelectoComponents.ExportSnapshots
  alias SelectoComponents.HostScope
  alias SelectoComponents.ScheduledExports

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

      if IO.iodata_to_binary(query) =~ "count(*)",
        do: {:ok, %{rows: [[1]], columns: ["total_rows"]}},
        else: {:ok, %{rows: [["Alpha", 1]], columns: ["c0", "id"]}}
    end
  end

  defmodule Store do
    def create_exported_view(attrs, _opts), do: {:ok, attrs}
    def update_exported_view(view, attrs, _opts), do: {:ok, Map.merge(view, attrs)}
    def create_scheduled_export(attrs, _opts), do: {:ok, attrs}
    def update_scheduled_export(export, attrs, _opts), do: {:ok, Map.merge(export, attrs)}
    def create_scheduled_export_run(attrs, _opts), do: {:ok, attrs}
    def update_scheduled_export_run(run, attrs, _opts), do: {:ok, Map.merge(run, attrs)}
  end

  defmodule Delivery do
    def deliver_email(_payload, _delivery, _opts), do: {:ok, %{}}
  end

  test "an export keeps the tenant, required filters and host filters of its page" do
    host =
      selecto()
      |> Selecto.with_tenant(7)
      |> Selecto.Tenant.require_tenant_filter({"region", "west"})
      |> Selecto.filter([{"site_id", 31}])

    assert {:ok, _payload, _stats} = host |> assigns() |> snapshot() |> render()
    assert_scoped_queries(["tenant_id", "region", "site_id"], [7, "west", 31])
  end

  test "an export shows the columns that its page could, and no more" do
    domain = put_in(domain(), [:source, :columns, :name, :capability], "orders.name")

    page = fn capabilities ->
      Selecto.configure!(domain, self(),
        adapter: RecordingAdapter,
        validate: false,
        capabilities: capabilities
      )
      |> Selecto.with_tenant(7)
      |> assigns()
      |> snapshot()
    end

    assert {:ok, _payload, _stats} = render(page.(["orders.name"]))
    assert Enum.any?(flush_queries(), fn {sql, _} -> sql =~ "name" end)

    render(page.([]))
    refute Enum.any?(flush_queries(), fn {sql, _} -> sql =~ "name" end)
  end

  test "a page that has already run exports its host scope, not its user filters" do
    host = Selecto.filter(selecto(), [{"site_id", 31}])
    params = %{"view_mode" => "detail", "filters" => user_filter(), "selected" => selected()}
    socket = host |> socket() |> then(&Plan.put_scope_baseline(&1, Plan.build(params, &1)))
    planned = socket.assigns.selecto_scope_baseline.planned

    assert {"name", "Alpha"} in planned.set.filtered or
             Enum.any?(planned.set.filtered, &(elem(&1, 0) == "name"))

    with_baseline =
      Map.put(assigns(planned), :selecto_scope_baseline, socket.assigns.selecto_scope_baseline)

    # Components that are not handed the baseline still tell the two apart.
    for assigns <- [with_baseline, assigns(planned)] do
      assert snapshot(assigns).host_scope.filters == [{"site_id", 31}]
    end
  end

  test "a planned query without host scope exports no user filter as host scope" do
    plan =
      Plan.build(
        %{"view_mode" => "detail", "filters" => user_filter(), "selected" => selected()},
        socket(selecto())
      )

    assert snapshot(assigns(plan.selecto)).host_scope.filters == []
  end

  test "a tenant_context is enforced even when the page's query has no tenant" do
    assert {:ok, _payload, _stats} =
             selecto() |> assigns(%{tenant_context: %{tenant_id: 7}}) |> snapshot() |> render()

    assert_scoped_queries(["tenant_id"], [7])
  end

  test "a tenant_context that nothing enforces is refused before any query" do
    domain = update_in(domain(), [:source], &Map.delete(&1, :tenant_field))
    snapshot = domain |> selecto() |> assigns(%{tenant_context: %{tenant_id: 7}}) |> snapshot()

    assert {:error, %HostScope.Error{reason: :tenant_scope_unenforced}} = render(snapshot)
    refute_received {:sql, _sql, _params}

    # A provider whose connection belongs to the tenant says so.
    assert {:ok, _payload, _stats} = render(snapshot, %{tenant_id: 7})
    assert {:error, %HostScope.Error{}} = render(snapshot, %{tenant_id: 8})
  end

  test "a tenant_context cannot disagree with the query's tenant" do
    host = Selecto.with_tenant(selecto(), 7)

    assert_raise HostScope.Error, ~r/different tenant/, fn ->
      host |> assigns(%{tenant_context: %{tenant_id: 8}}) |> snapshot()
    end

    tampered = host |> assigns() |> snapshot() |> Map.put(:tenant_context, %{tenant_id: 8})
    assert {:error, %HostScope.Error{reason: :tenant_mismatch}} = render(tampered)
  end

  test "strict policy survives the export" do
    host = selecto()
    host = %{host | policy: %{host.policy | mode: :strict}}

    snapshot = host |> assigns() |> snapshot()
    assert {:ok, restored} = HostScope.restore_snapshot(selecto(), snapshot)
    assert restored.policy.mode == :strict
  end

  test "scope that cannot be persisted refuses the export" do
    unsupported = [
      put_in(selecto().set[:retarget_state], %{target: :orders}),
      put_in(selecto().set[:set_operations], [%{operation: :union}]),
      put_in(selecto().set[:ctes], [%{name: "allowed_rows"}]),
      put_in(selecto().set[:dynamic_joins], %{allowed_rows: %{type: :inner}}),
      Selecto.filter(selecto(), [{"id", {:in, selecto()}}])
    ]

    for host <- unsupported do
      assert_raise HostScope.Error, fn -> host |> assigns() |> snapshot() end

      assert {:error, %HostScope.Error{}} =
               ExportedViews.Service.create(Store, assigns(host), %{"name" => "Export"})

      assert {:error, %HostScope.Error{}} =
               ScheduledExports.Service.create(Store, assigns(host), %{"name" => "Export"})
    end
  end

  test "snapshots saved without a scope are refused before any query" do
    legacy = selecto() |> assigns() |> snapshot() |> Map.delete(:host_scope)

    assert {:error, %HostScope.Error{reason: :missing_host_scope}} = render(legacy)

    assert {:error, %HostScope.Error{reason: :missing_host_scope}} =
             ScheduledExports.Service.run_scheduled_export(
               Store,
               %{public_id: "old", snapshot_blob: ExportSnapshots.encode_term(legacy)},
               run_opts()
             )

    refute_received {:sql, _sql, _params}
  end

  test "exported views and scheduled exports run inside the scope end to end" do
    host = selecto() |> Selecto.with_tenant(7) |> Selecto.filter([{"site_id", 31}])

    assert {:ok, _view} =
             ExportedViews.Service.create(Store, assigns(host), %{"name" => "Export"}, run_opts())

    assert_scoped_queries(["tenant_id", "site_id"], [7, 31])

    assert {:ok, export} =
             ScheduledExports.Service.create(Store, assigns(host), %{
               "name" => "Export",
               "recipients" => ["ops@example.com"]
             })

    assert {:ok, _result} =
             ScheduledExports.Service.run_scheduled_export(Store, export, run_opts())

    assert_scoped_queries(["tenant_id", "site_id"], [7, 31])
  end

  test "sorting an embedded export keeps its scope" do
    snapshot = selecto() |> Selecto.with_tenant(7) |> assigns() |> snapshot()

    socket =
      Component.assign(%Phoenix.LiveView.Socket{},
        snapshot: snapshot,
        sort_by: nil,
        render_payload: nil,
        export_embed_opts: [runtime: runtime()]
      )

    assert {:noreply, socket} =
             ExportedViews.EmbedLive.handle_info(
               {:rerun_query_with_sort, [{"name", :desc}]},
               socket
             )

    assert socket.assigns.render_payload.executed
    assert_scoped_queries(["tenant_id"], [7])
  end

  test "an export with an invalid IP allowlist is not saved" do
    assert {:error, {:invalid_ip_allowlist, ["office"]}} =
             ExportedViews.Service.create(
               Store,
               assigns(selecto()),
               %{"name" => "Export", "ip_allowlist_text" => "office"},
               run_opts()
             )

    refute_received {:sql, _sql, _params}
  end

  defp assert_scoped_queries(columns, values) do
    queries = flush_queries()
    assert queries != []

    for {sql, params} <- queries do
      [_select, where] = String.split(sql, ~r/\bwhere\b/i, parts: 2)
      for column <- columns, do: assert(where =~ column)
      for value <- values, do: assert(value in params)
    end
  end

  defp flush_queries do
    receive do
      {:sql, sql, params} -> [{sql, params} | flush_queries()]
    after
      0 -> []
    end
  end

  defp render(snapshot, metadata \\ %{}) do
    {:ok, persisted} = snapshot |> ExportSnapshots.encode_term() |> ExportSnapshots.decode_term()
    Renderer.render_snapshot(persisted, runtime: runtime(metadata))
  end

  defp run_opts, do: [runtime: runtime(), delivery_adapter: Delivery]

  defp runtime(metadata \\ %{}),
    do: %{adapter: RecordingAdapter, connection: self(), metadata: metadata}

  defp snapshot(assigns), do: ExportSnapshots.build_snapshot(assigns)

  defp assigns(selecto, extra \\ %{}) do
    Map.merge(
      %{
        selecto: selecto,
        views: [{:detail, SelectoComponents.Views.Detail, "Detail", %{}}],
        view_config: %{
          view_mode: "detail",
          filters: [],
          views: %{detail: %{selected: [{"c0", "name", %{}}], order_by: []}}
        },
        path: "/orders"
      },
      extra
    )
  end

  defp socket(selecto) do
    Component.assign(
      %Phoenix.LiveView.Socket{},
      Map.merge(assigns(selecto), %{sort_by: nil, presentation_context: %{}})
    )
  end

  defp selected, do: %{"k0" => %{"field" => "name", "index" => "0", "uuid" => "c0"}}

  defp user_filter do
    %{
      "f1" => %{
        "uuid" => "f1",
        "section" => "filters",
        "filter" => "name",
        "comp" => "=",
        "value" => "Alpha"
      }
    }
  end

  defp selecto(domain \\ domain()),
    do: Selecto.configure!(domain, self(), adapter: RecordingAdapter, validate: false)

  defp domain do
    %{
      name: "HostScopeExport",
      source: %{
        source_table: "orders",
        primary_key: :id,
        tenant_field: :tenant_id,
        fields: [:id, :tenant_id, :site_id, :region, :name],
        redact_fields: [],
        columns: %{
          id: %{type: :integer},
          tenant_id: %{type: :integer},
          site_id: %{type: :integer},
          region: %{type: :string},
          name: %{type: :string}
        },
        associations: %{}
      },
      schemas: %{},
      joins: %{}
    }
  end
end
