defmodule SelectoComponents.Views.Map.SecurityTest do
  use ExUnit.Case, async: true

  alias SelectoComponents.Execution.QueryHelpers
  alias SelectoComponents.Session.Codec
  alias SelectoComponents.Views.Map.{Component, Process}

  @source File.read!("lib/selecto_components/views/map/component.ex")
  @attack ~s[rgb("><img src=x onerror=alert(1)>)]

  test "a request cannot set the attribution Leaflet renders as HTML" do
    for params <- [
          %{"attribution" => "<img src=x onerror=alert(1)>"},
          %{attribution: "<img src=x onerror=alert(1)>"}
        ] do
      refute Map.has_key?(Process.param_to_state(params, nil), :attribution)
    end

    socket = %Phoenix.LiveView.Socket{
      assigns: %{
        __changed__: %{},
        selecto: selecto(),
        views: [{:map, SelectoComponents.Views.Map, "Map", %{}}],
        view_config: %{view_mode: "map", filters: [], views: %{}}
      }
    }

    params = %{
      "view_mode" => "map",
      "attribution" => "<img src=x onerror=alert(1)>",
      "popup_field" => "name"
    }

    config = Codec.params_to_view_config(params, socket)
    assert inspect(config) =~ "popup_field"
    refute inspect(config) =~ "onerror"
  end

  test "the attribution of the host's options is what the map shows" do
    selecto = selecto()
    host = %{map_view: %{attribution: "&copy; Host tiles"}}
    params = %{"attribution" => "<img src=x onerror=alert(1)>"}

    {view_set, _meta} = Process.view(host, params, Selecto.columns(selecto), [], selecto)

    assert view_set.map_attribution == "&copy; Host tiles"
    refute inspect(view_set) =~ "onerror"
  end

  test "only whole color values are colors" do
    for color <- [
          @attack,
          "rgba(1,2,3,0.5);background:url(//evil)",
          "rgb(1,2)",
          "rgb(a,b,c)",
          "rgb(1,2,3)\n",
          "hsl(1,2%,3%)<b>",
          "#12",
          "#12345",
          "#1234567",
          "#fff\"",
          "url(x)",
          "expression",
          "",
          nil,
          :red
        ] do
      refute Component.css_color?(color), inspect(color)
    end

    for color <- [
          "#fff",
          "#FFFA",
          "#1d4ed8",
          "#1d4ed8cc",
          "rgb(1, 2, 3)",
          "RGBA(1,2,3,0.5)",
          "rgba(1,2,3,.5)",
          "rgb(1 2 3 / 50%)",
          "hsl(120, 50%, 50%)",
          "red",
          "Teal"
        ] do
      assert Component.css_color?(color), color
    end
  end

  test "popups and track arrows reach Leaflet as elements, not HTML" do
    assert @source =~ "content.textContent = String(popup);"
    assert @source =~ "layer.bindPopup(content);"
    assert @source =~ "arrow.textContent = String("
    assert @source =~ "html: arrow,"

    refute @source =~ "bindPopup(String("
    refute @source =~ "innerHTML"
    refute @source =~ ~r/html: *`/
  end

  test "max_points is clamped and limits the query" do
    limit = Process.max_points_limit()
    assert limit == 10_000

    for {given, used} <- [{"999999999", limit}, {"250", 250}, {"0", 1}, {"-5", 1}] do
      assert Process.normalize_config(%{"max_points" => given}).max_points == used
    end

    for {given, used} <- [{250, 250}, {999_999, limit}, {nil, limit}, {"5; drop", limit}] do
      selecto = selecto()

      selecto =
        %{selecto | set: Map.merge(selecto.set, %{map_layers: [], map_max_points: given})}
        |> Selecto.select(["name"])

      QueryHelpers.execute_query_with_pagination(selecto, %{}, %{}, %{assigns: %{}})
      assert_received {:sql, sql}
      assert sql =~ ~r/limit #{used}\b/i
    end
  end

  defmodule RecordingAdapter do
    @behaviour Selecto.DB.Adapter

    defdelegate name, to: SelectoComponents.TestAdapter
    defdelegate placeholder(index), to: SelectoComponents.TestAdapter
    defdelegate quote_identifier(name), to: SelectoComponents.TestAdapter
    defdelegate supports?(feature), to: SelectoComponents.TestAdapter
    defdelegate capability(feature), to: SelectoComponents.TestAdapter
    defdelegate type_family(type), to: SelectoComponents.TestAdapter

    def connect(connection), do: {:ok, connection}
    def execute(test_pid, query, _params, _opts), do: record(test_pid, query)
    def execute_raw(test_pid, query, _params), do: record(test_pid, query)

    defp record(test_pid, query) do
      send(test_pid, {:sql, IO.iodata_to_binary(query)})
      {:ok, %{rows: [], columns: []}}
    end
  end

  defp selecto do
    domain = %{
      name: "Map",
      source: %{
        source_table: "sites",
        primary_key: :id,
        fields: [:id, :name, :location],
        redact_fields: [],
        columns: %{
          id: %{type: :integer},
          name: %{type: :string},
          location: %{type: :geometry}
        },
        associations: %{}
      },
      schemas: %{},
      joins: %{}
    }

    Selecto.configure!(domain, self(), adapter: RecordingAdapter, validate: false)
  end
end
