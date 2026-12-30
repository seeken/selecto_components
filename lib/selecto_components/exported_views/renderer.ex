defmodule SelectoComponents.ExportedViews.Renderer do
  @moduledoc false

  alias SelectoComponents.ExportedViews
  alias SelectoComponents.ExportedViews.StateBuilder
  alias SelectoComponents.Form.ParamsState
  alias SelectoComponents.HostScope

  @spec render_snapshot(map(), keyword()) :: {:ok, map(), map()} | {:error, term()}
  def render_snapshot(snapshot, opts \\ []) when is_map(snapshot) do
    with {:ok, scope} <- HostScope.fetch(snapshot),
         {:ok, runtime} <- SelectoComponents.RuntimeProvider.resolve(snapshot, opts),
         {:ok, selecto} <-
           snapshot.domain
           |> Selecto.configure!(runtime.connection,
             adapter: runtime.adapter,
             capabilities: Map.get(scope, :capabilities, []),
             validate: false
           )
           |> HostScope.restore_snapshot(snapshot, runtime.metadata) do
      assigns =
        snapshot.views
        |> StateBuilder.initial_assigns(selecto)
        |> Map.put(:path, snapshot[:path])
        |> Map.put(:sort_by, Keyword.get(opts, :sort_by))

      socket = %Phoenix.LiveView.Socket{assigns: assigns}
      params = normalize_params(snapshot.params)
      rendered_socket = ParamsState.view_from_params(params, socket)
      render_payload = build_render_payload(rendered_socket.assigns, params)

      {:ok, render_payload, render_stats(render_payload)}
    end
  rescue
    error -> {:error, error}
  end

  defp build_render_payload(assigns, params) do
    %{
      selecto: cache_metadata(assigns.selecto),
      views: assigns.views,
      query_results: assigns.query_results,
      view_meta: Map.put(assigns.view_meta || %{}, :row_click_action, ""),
      applied_view: assigns.applied_view || Map.get(params, "view_mode", "detail"),
      executed: assigns.executed,
      execution_error: assigns.execution_error,
      last_query_info: assigns.last_query_info || %{},
      params: params,
      used_params: params,
      enable_modal_detail: false,
      component_errors: []
    }
  end

  # Cached results need display metadata, never a live runtime or executable
  # query-builder closures. New reads reopen the authorized snapshot runtime.
  defp cache_metadata(%Selecto{} = selecto) do
    %{selecto | connection: nil, runtime: nil}
    |> Map.to_list()
    |> Map.new(fn {key, value} -> {key, cache_metadata(value)} end)
  end

  defp cache_metadata(value)
       when is_function(value) or is_pid(value) or is_port(value) or is_reference(value), do: nil

  defp cache_metadata(value) when is_map(value),
    do: Map.new(Map.to_list(value), fn {key, item} -> {key, cache_metadata(item)} end)

  defp cache_metadata(value) when is_list(value), do: Enum.map(value, &cache_metadata/1)

  defp cache_metadata(value) when is_tuple(value),
    do: value |> Tuple.to_list() |> Enum.map(&cache_metadata/1) |> List.to_tuple()

  defp cache_metadata(value), do: value

  defp render_stats(render_payload) do
    row_count = row_count(render_payload.query_results)
    payload_bytes = byte_size(ExportedViews.encode_term(render_payload))

    %{
      row_count: row_count,
      payload_bytes: payload_bytes,
      execution_time_ms: render_payload.last_query_info[:timing]
    }
  end

  defp row_count({rows, _columns, _aliases}) when is_list(rows), do: length(rows)
  defp row_count(_), do: 0

  defp normalize_params(params) when is_map(params) do
    params =
      params
      |> stringify_keys()
      |> maybe_disable_detail_row_action()

    Map.put_new(params, "view_mode", "detail")
  end

  defp stringify_keys(map) when is_map(map) do
    Map.new(map, fn {key, value} -> {to_string(key), stringify_value(value)} end)
  end

  defp stringify_value(value) when is_map(value), do: stringify_keys(value)
  defp stringify_value(value) when is_list(value), do: Enum.map(value, &stringify_value/1)
  defp stringify_value(value), do: value

  defp maybe_disable_detail_row_action(%{"view_mode" => "detail"} = params) do
    Map.put(params, "row_click_action", "")
  end

  defp maybe_disable_detail_row_action(params), do: params
end
