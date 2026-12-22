defmodule SelectoComponents.Filter.LookupOptions do
  @moduledoc """
  Loads the id and name pairs offered by lookup, star and tag filters.

  When the host limits the Selecto's rows, the options are read through that
  Selecto, so they name only values found in rows the page may read. If the
  scope cannot be applied to the lookup, no options are returned. Without any
  host scope, the whole lookup table is listed.
  """

  require Logger

  alias SelectoComponents.DBSupport
  alias SelectoComponents.HostScope

  @identifier_regex ~r/^[a-zA-Z_][a-zA-Z0-9_]*(\.[a-zA-Z_][a-zA-Z0-9_]*)*$/

  @type option :: %{id: String.t(), name: String.t()}

  @doc """
  Returns the options for a lookup `config`.

  `config` holds `:source_table`, `:id_field`, `:display_field` and, for
  unscoped lookups only, a raw `:query_where` with its `:query_params`. Its
  `:colid` picks the join when several reach the same table.
  """
  @spec list(term(), map(), pos_integer()) :: [option()]
  def list(selecto, config, limit) do
    if is_nil(Map.get(config, :source_table)) do
      []
    else
      case fetch(selecto, config, limit) do
        {:ok, rows} ->
          Enum.map(rows, fn [id, name] -> %{id: option_id(id), name: to_string(name)} end)

        {:error, reason} ->
          Logger.warning("No options for multi-select filter: #{describe(reason)}")
          []
      end
    end
  rescue
    exception ->
      Logger.warning("No options for multi-select filter: #{describe(exception)}")
      []
  end

  @doc "An option id as the text a filter submits."
  @spec option_id(term()) :: String.t()
  def option_id(id) when is_binary(id) do
    case Ecto.UUID.load(id) do
      {:ok, uuid} -> uuid
      :error -> id
    end
  end

  def option_id(id), do: to_string(id)

  defp fetch(selecto, config, limit) do
    if HostScope.scoped?(selecto),
      do: fetch_scoped(selecto, config, limit),
      else: fetch_table(selecto, config, limit)
  end

  # Raw SQL written for the lookup table cannot be combined with the scoped
  # query, and dropping either would offer values the host excluded.
  defp fetch_scoped(_selecto, %{query_where: where}, _limit)
       when is_binary(where) and where != "",
       do: {:error, :query_where_in_scoped_lookup}

  defp fetch_scoped(selecto, config, limit) do
    with {:ok, id_column, name_column} <- lookup_columns(selecto, config),
         {:ok, query} <- HostScope.side_query(selecto),
         {:ok, {rows, _columns, _aliases}} <-
           query
           |> Selecto.select([{:field, id_column, "id"}, {:field, name_column, "name"}])
           |> Selecto.filter([{name_column, :not_null}])
           |> Selecto.group_by([id_column, name_column])
           |> Selecto.order_by([name_column])
           |> Selecto.limit(limit)
           |> Selecto.execute() do
      {:ok, Enum.map(rows, &row_to_list/1)}
    end
  end

  defp row_to_list(row) when is_tuple(row), do: Tuple.to_list(row)
  defp row_to_list(row), do: row

  defp lookup_columns(selecto, config) do
    columns = selecto |> Selecto.columns() |> Map.keys() |> MapSet.new(&to_string/1)
    {id_field, display_field} = fields(config)

    pairs =
      selecto
      |> lookup_prefixes(config)
      |> Enum.map(&{&1 <> to_string(id_field), &1 <> to_string(display_field)})
      |> Enum.filter(fn {id, name} -> id in columns and name in columns end)

    case pairs do
      [{id, name}] -> {:ok, id, name}
      [] -> {:error, :lookup_not_joined}
      _several -> {:error, :ambiguous_lookup}
    end
  end

  # The prefixes under which the query knows the lookup table's columns.
  defp lookup_prefixes(selecto, config) do
    domain = Selecto.domain(selecto)

    schemas =
      for {name, schema} <- Map.get(domain, :schemas, %{}),
          to_string(Map.get(schema, :source_table)) == to_string(config.source_table),
          do: to_string(name)

    joins =
      for {column, _definition} <- Selecto.columns(selecto),
          [join, _field] <- [column |> to_string() |> String.split(".", parts: 2)],
          uniq: true,
          do: join

    reachable = Enum.filter(joins, &(queryable(domain, &1) in schemas))

    root =
      if to_string(domain.source.source_table) == to_string(config.source_table),
        do: [""],
        else: []

    case config |> Map.get(:colid) |> to_string() |> String.split(".", parts: 2) do
      [join, _field] when join != "" ->
        Enum.filter(reachable, &(&1 == join)) |> Enum.map(&(&1 <> "."))

      _no_join ->
        root ++ Enum.map(reachable, &(&1 <> "."))
    end
  end

  defp queryable(domain, join) do
    sources = [domain.source | Map.values(Map.get(domain, :schemas, %{}))]

    Enum.find_value(sources, fn source ->
      Enum.find_value(Map.get(source, :associations, %{}), fn {name, association} ->
        if to_string(name) == join, do: to_string(Map.get(association, :queryable))
      end)
    end)
  end

  defp fetch_table(selecto, config, limit) do
    {id_field, display_field} = fields(config)
    where = Map.get(config, :query_where)

    with {:ok, table} <- quote_identifier(selecto, config.source_table),
         {:ok, id} <- quote_identifier(selecto, id_field),
         {:ok, name} <- quote_identifier(selecto, display_field),
         {:ok, placeholder} <- placeholder(selecto, 1) do
      query = """
      SELECT #{id} as id, #{name} as name
      FROM #{table}
      WHERE #{name} IS NOT NULL
      #{if is_binary(where) and where != "", do: "AND #{where}"}
      ORDER BY #{name}
      LIMIT #{placeholder}
      """

      params = [limit | Map.get(config, :query_params, [])]

      with {:ok, {rows, _columns, _aliases}} <-
             DBSupport.execute_raw_query(selecto, query, params, ["id", "name"]),
           do: {:ok, Enum.map(rows, &row_to_list/1)}
    end
  end

  defp fields(config),
    do: {Map.get(config, :id_field, :id), Map.get(config, :display_field, :name)}

  defp quote_identifier(selecto, value) when is_atom(value) or is_binary(value) do
    name = value |> to_string() |> String.trim()
    adapter = DBSupport.adapter(selecto)

    cond do
      not Regex.match?(@identifier_regex, name) ->
        {:error, :invalid_identifier}

      not Selecto.AdapterSupport.callback_available?(adapter, :quote_identifier, 1) ->
        {:error, :identifier_quoting_unavailable}

      true ->
        {:ok, name |> String.split(".") |> Enum.map_join(".", &adapter.quote_identifier/1)}
    end
  end

  defp quote_identifier(_selecto, _value), do: {:error, :invalid_identifier}

  defp placeholder(selecto, index) do
    adapter = DBSupport.adapter(selecto)

    if Selecto.AdapterSupport.callback_available?(adapter, :placeholder, 1),
      do: {:ok, index |> adapter.placeholder() |> IO.iodata_to_binary()},
      else: {:error, :placeholder_unavailable}
  end

  defp describe(reason) when is_exception(reason), do: Exception.message(reason)
  defp describe(reason), do: inspect(reason)
end
