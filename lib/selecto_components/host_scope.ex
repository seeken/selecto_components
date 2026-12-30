defmodule SelectoComponents.HostScope do
  @moduledoc """
  The row scope a host attached to its `Selecto`, separate from user filters.

  A host limits what a page may read by attaching a tenant, required filters or
  plain `Selecto.filter/2` predicates to the Selecto it assigns. Exports persist
  a view and rebuild its query later, and lookup filters run a side query, so
  both need that scope on its own:

    * `capture/2` reads it as plain data, or refuses scope that plain data
      cannot carry (a retarget, a set operation, a host-attached CTE).
    * `persist!/3` is `capture/2` for a snapshot. It also refuses callbacks,
      live handles and nested queries.
    * `restore/2` puts a captured scope on a freshly configured Selecto.

  Every failure is an error, never a wider query.
  """

  alias SelectoComponents.Tenant

  defmodule Error do
    @moduledoc "Raised when a host's row scope cannot be persisted or restored."
    defexception [:message, :reason]
  end

  @version 1

  # Parts of a query that decide which rows it reads and that filters, required
  # filters and a tenant do not describe.
  @structural_keys [
    :retarget_state,
    :set_operations,
    :lateral_joins,
    :unnest,
    :values_clauses,
    :dynamic_joins,
    :tablesample,
    :qualify,
    :trusted_domain_filter,
    :policy_members,
    :related_row_condition,
    :related_row_tenant_scope
  ]

  # Scope kept in the query set under the same key when it is restored.
  @carried_keys [:required_filters, :engine_tenant_filters, :post_retarget_filters]
  # The clock and zone that relative dates in host filters are read in.
  @clock_keys [:timezone, :as_of]

  @type scope :: map()

  @doc """
  The filters the host attached with `Selecto.filter/2`.

  A planned Selecto also holds the user's filters. Planning records the host's
  own under `:host_filtered`, so those are returned when they are recorded. For
  a Selecto that was never planned, every filter is the host's.
  """
  @spec filters(map()) :: [term()]
  def filters(selecto) do
    set = query_set(selecto)

    case Map.fetch(set, :host_filtered) do
      {:ok, host_filters} -> List.wrap(host_filters)
      :error -> List.wrap(Map.get(set, :filtered))
    end
  end

  @doc "Whether the host limited the rows this Selecto may read."
  @spec scoped?(map()) :: boolean()
  def scoped?(selecto) do
    filters(selecto) != [] or required_filters(selecto) != [] or
      tenant_scoped?(Map.get(selecto, :tenant)) or tenant_required?(selecto) or
      structural_keys(selecto) != []
  end

  @doc """
  Reads the host scope as plain data.

  `:allowed_ctes` names CTEs, and the joins they add, that the caller restores
  itself; any other CTE or join is refused.
  """
  @spec capture(map(), keyword()) :: {:ok, scope()} | {:error, Error.t()}
  def capture(selecto, opts \\ []) do
    allowed = Keyword.get(opts, :allowed_ctes, [])

    case structural_keys(selecto, allowed) ++ foreign_ctes(selecto, allowed) do
      [] ->
        set = query_set(selecto)

        {:ok,
         %{
           version: @version,
           filters: filters(selecto),
           set: Map.take(set, @carried_keys ++ @clock_keys),
           tenant: Map.get(selecto, :tenant),
           tenant_limits: Map.get(selecto, :tenant_limits, []),
           policy: Map.get(selecto, :policy),
           capabilities: capabilities(selecto)
         }}

      parts ->
        {:error,
         error(
           {:unsupported_scope, parts},
           "The query's host scope uses #{Enum.map_join(parts, ", ", &inspect/1)}, " <>
             "which cannot be rebuilt later"
         )}
    end
  end

  @doc """
  Captures the host scope for a persisted snapshot, or raises `HostScope.Error`.
  """
  @spec persist!(map(), term(), keyword()) :: scope()
  def persist!(selecto, tenant_context, opts \\ []) do
    with {:ok, scope} <- capture(selecto, opts),
         :ok <- ensure_plain_data(scope),
         :ok <- ensure_plain_data(tenant_context),
         {:ok, context} <- normalize_context(tenant_context),
         :ok <- ensure_same_tenant(scope.tenant, context) do
      scope
    else
      {:error, %Error{} = error} -> raise error
    end
  end

  @doc "Reads the scope a snapshot carries. Snapshots without one are refused."
  @spec fetch(map()) :: {:ok, scope()} | {:error, Error.t()}
  def fetch(%{host_scope: %{version: @version, filters: filters, set: set} = scope})
      when is_list(filters) and is_map(set),
      do: {:ok, scope}

  def fetch(_snapshot) do
    {:error,
     error(
       :missing_host_scope,
       "This export was saved without its row scope. Delete it and create it again"
     )}
  end

  # What the host said that the caller of this Selecto has.
  defp capabilities(%Selecto{} = selecto), do: Selecto.capabilities(selecto)
  defp capabilities(_selecto), do: []

  @doc "Puts a captured scope on a Selecto that holds no user filters."
  @spec restore(map(), scope()) :: map()
  def restore(selecto, scope) do
    set =
      selecto
      |> query_set()
      |> Map.drop([:host_filtered | @carried_keys ++ @clock_keys])
      |> Map.merge(%{required_filters: [], post_retarget_filters: []})
      |> Map.merge(scope.set)
      |> Map.put(:filtered, scope.filters)

    %{
      selecto
      | set: set,
        tenant: scope.tenant,
        policy: Map.get(scope, :policy) || selecto.policy
    }
    # Earlier selecto releases have no such field.
    |> Map.replace(:tenant_limits, Map.get(scope, :tenant_limits, []))
  end

  @doc """
  An empty query that keeps the host's scope and drops the user's view.

  Lookup filters read their options with it.
  """
  @spec side_query(map()) :: {:ok, map()} | {:error, Error.t()}
  def side_query(%Selecto{} = selecto) do
    set = query_set(selecto)
    # CTEs and joins stay in place: whoever attached them, they only narrow.
    joins = set |> Map.get(:dynamic_joins) |> join_names()
    ctes = set |> Map.get(:ctes) |> List.wrap() |> Enum.map(&cte_name/1)

    with {:ok, scope} <- capture(selecto, allowed_ctes: joins ++ ctes) do
      kept = Map.take(set, [:ctes, :dynamic_joins])
      empty = %{selected: [], group_by: [], order_by: []}

      {:ok,
       %{selecto | set: Map.merge(kept, empty)}
       |> restore(scope)
       |> Selecto.Tenant.mark_host_scope()
       |> Selecto.apply_tenant_scope()}
    end
  end

  defp join_names(joins) when is_map(joins), do: joins |> Map.keys() |> Enum.map(&to_string/1)
  defp join_names(_joins), do: []

  @doc """
  Restores a snapshot's scope and its `:tenant_context` on `selecto`.

  A tenant context that the query does not already enforce is bound to the
  domain's tenant field. When there is no such field, the export is refused
  unless host filters scope it, or the runtime provider confirms that the
  connection itself belongs to the tenant with `metadata: %{tenant_id: id}`.
  """
  @spec restore_snapshot(map(), map(), map()) :: {:ok, map()} | {:error, Error.t()}
  def restore_snapshot(selecto, snapshot, runtime_metadata \\ %{}) do
    with {:ok, scope} <- fetch(snapshot) do
      raw_context = Map.get(snapshot, :tenant_context)

      with {:ok, context} <- normalize_context(raw_context),
           :ok <- ensure_same_tenant(scope.tenant, context) do
        selecto
        |> restore(scope)
        |> bind_tenant(context, raw_context, runtime_metadata)
      end
    end
  rescue
    exception ->
      {:error, error({:restore_failed, exception.__struct__}, Exception.message(exception))}
  end

  defp bind_tenant(selecto, nil, _raw_context, _metadata), do: {:ok, selecto}

  defp bind_tenant(selecto, context, raw_context, metadata) do
    with {:ok, selecto} <- bind_required_filters(selecto, raw_context),
         {:ok, selecto} <- bind_prefix(selecto, context.prefix),
         do: bind_tenant_id(selecto, context.tenant_id, raw_context, metadata)
  end

  defp bind_required_filters(selecto, raw_context) do
    case raw_context |> context_value(:required_filters) |> List.wrap() do
      [] -> {:ok, selecto}
      filters -> {:ok, Selecto.with_tenant(selecto, %{required_filters: filters})}
    end
  end

  defp bind_prefix(selecto, prefix) when prefix in [nil, ""], do: {:ok, selecto}

  defp bind_prefix(selecto, prefix) do
    case tenant_value(selecto.tenant, :prefix) do
      nil -> {:ok, Selecto.with_tenant(selecto, %{prefix: prefix})}
      _same_prefix -> {:ok, selecto}
    end
  end

  defp bind_tenant_id(selecto, tenant_id, _raw_context, _metadata) when tenant_id in [nil, ""],
    do: {:ok, selecto}

  defp bind_tenant_id(selecto, tenant_id, raw_context, metadata) do
    tenant_field = context_value(raw_context, :tenant_field) || domain_tenant_field(selecto)

    cond do
      not is_nil(tenant_value(selecto.tenant, :tenant_id)) ->
        {:ok, selecto}

      not is_nil(tenant_field) ->
        {:ok,
         selecto
         |> Selecto.with_tenant(%{tenant_id: tenant_id, tenant_field: tenant_field})
         |> Selecto.apply_tenant_scope()}

      filters(selecto) != [] or required_filters(selecto) != [] or
          not is_nil(tenant_value(selecto.tenant, :prefix)) ->
        {:ok, selecto}

      to_string(context_value(metadata, :tenant_id)) == to_string(tenant_id) ->
        {:ok, selecto}

      true ->
        {:error,
         error(
           :tenant_scope_unenforced,
           "The export names a tenant, but nothing limits its rows to that tenant. " <>
             "Declare the domain's tenant_field, attach host filters, or return " <>
             "metadata: %{tenant_id: id} from the runtime provider"
         )}
    end
  end

  defp normalize_context(nil), do: {:ok, nil}

  defp normalize_context(tenant_id) when is_number(tenant_id),
    do: normalize_context(%{tenant_id: tenant_id})

  defp normalize_context(context) do
    case Tenant.normalize_context(context) do
      nil -> {:error, error(:invalid_tenant_context, "The tenant_context is not usable")}
      normalized -> {:ok, normalized}
    end
  end

  defp ensure_same_tenant(_tenant, nil), do: :ok

  defp ensure_same_tenant(tenant, context) do
    conflict? =
      Enum.any?([:tenant_id, :prefix], fn key ->
        attached = tenant_value(tenant, key)
        named = Map.get(context, key)

        attached not in [nil, ""] and named not in [nil, ""] and
          to_string(attached) != to_string(named)
      end)

    if conflict? do
      {:error,
       error(
         :tenant_mismatch,
         "The tenant_context names a different tenant than the query is limited to"
       )}
    else
      :ok
    end
  end

  # Nested queries hold a runtime, and with it a connection or its options.
  defp ensure_plain_data(term) do
    if plain_data?(term) do
      :ok
    else
      {:error,
       error(
         :unpersistable_scope,
         "The query's host scope holds a callback, a live handle or a nested query, " <>
           "so it cannot be saved with an export"
       )}
    end
  end

  defp plain_data?(%Selecto{}), do: false
  defp plain_data?(%Selecto.Runtime.Context{}), do: false

  defp plain_data?(term)
       when is_function(term) or is_pid(term) or is_port(term) or is_reference(term),
       do: false

  defp plain_data?([head | tail]), do: plain_data?(head) and plain_data?(tail)
  defp plain_data?(term) when is_tuple(term), do: term |> Tuple.to_list() |> plain_data?()
  defp plain_data?(term) when is_map(term), do: term |> Map.to_list() |> plain_data?()
  defp plain_data?(_term), do: true

  defp structural_keys(selecto, allowed_joins \\ []) do
    set =
      selecto
      |> query_set()
      |> Map.update(:dynamic_joins, nil, &reject_joins(&1, allowed_joins))

    Enum.filter(@structural_keys, &(Map.get(set, &1) not in [nil, false, [], %{}]))
  end

  defp reject_joins(joins, allowed) when is_map(joins),
    do: Map.reject(joins, fn {id, _join} -> to_string(id) in allowed end)

  defp reject_joins(joins, _allowed), do: joins

  defp foreign_ctes(selecto, allowed) do
    ctes = selecto |> query_set() |> Map.get(:ctes) |> List.wrap()

    if Enum.all?(ctes, &(cte_name(&1) in allowed)), do: [], else: [:ctes]
  end

  defp cte_name(%{name: name}) when is_atom(name) or is_binary(name), do: to_string(name)
  defp cte_name(_cte), do: nil

  defp required_filters(%Selecto{} = selecto), do: Selecto.required_filters(selecto)

  defp required_filters(selecto),
    do: selecto |> query_set() |> Map.get(:required_filters) |> List.wrap()

  defp tenant_required?(%Selecto{} = selecto), do: Selecto.Tenant.tenant_required?(selecto)
  defp tenant_required?(_selecto), do: false

  defp tenant_scoped?(tenant) do
    Enum.any?(
      [:tenant_id, :prefix, :required_filters],
      &(tenant_value(tenant, &1) not in [nil, "", []])
    )
  end

  defp tenant_value(tenant, key), do: context_value(tenant, key)

  defp context_value(context, key) when is_list(context), do: Keyword.get(context, key)

  defp context_value(context, key) when is_map(context),
    do: Map.get(context, key) || Map.get(context, Atom.to_string(key))

  defp context_value(_context, _key), do: nil

  defp domain_tenant_field(selecto) do
    source = context_value(Map.get(selecto, :domain), :source)
    context_value(source, :tenant_field)
  end

  defp query_set(selecto), do: Map.get(selecto, :set) || %{}

  defp error(reason, message), do: %Error{reason: reason, message: message}
end
