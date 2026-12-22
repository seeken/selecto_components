defmodule SelectoComponents.QueryContract.IntentValidator do
  @moduledoc """
  Validates generated query intents against a query contract artifact.

  This module is intentionally non-executing. It checks whether a proposed
  intent only references fields, comparators, and sort fields exposed by the
  contract, but it does not build or run a Selecto query.
  """

  @supported_view_modes ~w(detail aggregate graph map timeseries)
  @sort_directions ~w(asc desc)
  @filter_field_keys [:field, :id, :filter]
  @comparator_keys [:comparator, :comp, :operator, :op]
  @metric_function_keys [:function, :aggregate_function, :aggregate, :format]

  # Names for the same part of a query. Only one of each group is executed, so
  # a request that fills two of them differently could be validated under one
  # and executed under the other.
  @parameter_aliases [
    [:selected, :select],
    [:aggregate, :aggregates, :metrics],
    [:order_by, :sort],
    [:filters]
  ]
  @graph_parameter_aliases [[:graph_group_by], [:graph_aggregate], [:group_by], [:x_axis]] ++
                             [[:y_axis], [:series], [:color_by]]

  @map_field_keys [
    :geometry_field,
    :latitude_field,
    :longitude_field,
    :track_path_field,
    :popup_field,
    :color_field,
    :track_by,
    :track_order_field
  ]

  @type diagnostic :: %{
          required(:code) => atom(),
          required(:path) => String.t(),
          required(:message) => String.t(),
          optional(:field) => String.t(),
          optional(:value) => term(),
          optional(:allowed) => [String.t()]
        }

  @type result :: %{valid?: boolean(), errors: [diagnostic()], warnings: [diagnostic()]}

  @spec validate(map(), map(), keyword()) :: result()
  def validate(contract, intent, opts \\ [])

  def validate(contract, intent, _opts) when is_map(contract) and is_map(intent) do
    indexes = indexes(contract)
    view_mode = intent_view_mode(intent)
    view_mode_errors = validate_view_mode(contract, view_mode)

    errors =
      view_mode_errors ++
        validate_parameter_aliases(intent) ++
        if view_mode_errors == [] do
          validate_mode_intent(view_mode, intent, indexes)
        else
          []
        end ++
        validate_sort_by(intent, indexes) ++
        validate_output_intent(intent, indexes)

    %{valid?: errors == [], errors: errors, warnings: []}
  end

  def validate(_contract, _intent, _opts) do
    %{
      valid?: false,
      errors: [
        error(
          :invalid_intent,
          "",
          "query intent must be a map"
        )
      ],
      warnings: []
    }
  end

  defp indexes(contract) do
    fields =
      contract
      |> map_get(:fields, [])
      |> list_or_empty()

    filters =
      contract
      |> map_get(:filters, [])
      |> list_or_empty()

    %{
      fields: Map.new(fields, &{string_id(map_get(&1, :id)), &1}),
      filters: Map.new(filters, &{string_id(map_get(&1, :id)), &1}),
      actions:
        contract
        |> map_get(:actions, [])
        |> list_or_empty()
        |> Map.new(&{string_id(map_get(&1, :id)), &1}),
      published_views:
        contract
        |> map_get(:published_views, [])
        |> list_or_empty()
        |> Map.new(&{string_id(map_get(&1, :id)), &1}),
      context: contract |> map_get(:context, %{}) |> map_or_empty()
    }
  end

  defp intent_view_mode(intent) do
    intent
    |> map_get(:view_mode, "detail")
    |> string_id()
  end

  defp validate_view_mode(contract, view_mode) do
    allowed_view_modes = allowed_view_modes(contract)

    cond do
      view_mode not in allowed_view_modes ->
        [
          error(:invalid_view_mode, "view_mode", "view mode is not exposed by this contract",
            value: view_mode,
            allowed: allowed_view_modes
          )
        ]

      view_mode not in @supported_view_modes ->
        [
          error(
            :unsupported_view_mode,
            "view_mode",
            "view mode intent validation is not supported yet",
            value: view_mode,
            allowed: @supported_view_modes
          )
        ]

      true ->
        []
    end
  end

  defp allowed_view_modes(contract) do
    context_modes =
      contract
      |> map_get(:context, %{})
      |> map_get(:view_modes, [])
      |> list_or_empty()
      |> Enum.map(&string_id/1)

    params_modes =
      contract
      |> map_get(:params_schema, %{})
      |> map_get(:view_mode, %{})
      |> map_get(:values, [])
      |> list_or_empty()
      |> Enum.map(&string_id/1)

    case Enum.uniq(context_modes ++ params_modes) do
      [] -> @supported_view_modes
      modes -> modes
    end
  end

  defp validate_mode_intent("detail", intent, indexes) do
    validate_selected(intent, indexes) ++
      validate_filters(intent, indexes) ++
      validate_order_by(intent, indexes)
  end

  defp validate_mode_intent("aggregate", intent, indexes) do
    validate_group_by(intent, indexes) ++
      validate_metrics(intent, indexes) ++
      validate_filters(intent, indexes) ++
      validate_order_by(intent, indexes)
  end

  defp validate_mode_intent(view_mode, intent, indexes)
       when view_mode in ["graph", "timeseries"] do
    group_keys = executed_keys(intent, [:graph_group_by, :group_by, :x_axis])
    metric_keys = executed_keys(intent, [:graph_aggregate, :aggregate, :y_axis])

    metric_keys =
      if metric_keys == [],
        do: Enum.filter([:metrics, :aggregates], &map_has_key?(intent, &1)) |> Enum.take(1),
        else: metric_keys

    Enum.flat_map(group_keys, &validate_groupable_fields(intent, indexes, [&1], "group_by")) ++
      Enum.flat_map(metric_keys, &validate_metrics(intent, indexes, [&1])) ++
      validate_groupable_fields(intent, indexes, [:series], "series") ++
      validate_groupable_fields(intent, indexes, [:color_by], "color_by") ++
      validate_filters(intent, indexes)
  end

  defp validate_mode_intent("map", intent, indexes) do
    validate_selected(intent, indexes) ++
      validate_map_fields(intent, indexes) ++
      validate_filters(intent, indexes) ++
      validate_order_by(intent, indexes)
  end

  defp validate_mode_intent(_view_mode, _intent, _indexes), do: []

  # A graph runs the first of these parameters that is a map. Those before it
  # are validated too: they name fields even though they are not executed.
  defp executed_keys(intent, keys) do
    keys
    |> Enum.filter(&map_has_key?(intent, &1))
    |> Enum.reduce_while([], fn key, acc ->
      if is_map(map_get(intent, key)),
        do: {:halt, [key | acc]},
        else: {:cont, [key | acc]}
    end)
    |> Enum.reverse()
  end

  defp validate_parameter_aliases(intent) do
    Enum.flat_map(@parameter_aliases ++ @graph_parameter_aliases, fn [name | _] = keys ->
      supplied = supplied_parameters(intent, keys)

      if supplied
         |> Enum.map(fn {_key, value} -> comparable(value) end)
         |> Enum.uniq()
         |> length() >
           1 do
        [
          error(
            :conflicting_parameters,
            Atom.to_string(name),
            "query intent gives the same parameter more than once with different values",
            value: supplied |> Enum.map(fn {key, _value} -> to_string(key) end) |> Enum.uniq()
          )
        ]
      else
        []
      end
    end)
  end

  defp supplied_parameters(intent, keys) do
    for key <- keys,
        spelling <- [key, Atom.to_string(key)],
        {:ok, value} <- [Map.fetch(intent, spelling)],
        not is_nil(value),
        do: {spelling, value}
  end

  # Keys and scalars as text, so atom- and string-keyed copies compare equal.
  defp comparable(value) when is_struct(value), do: value

  defp comparable(value) when is_map(value),
    do: Map.new(value, fn {key, item} -> {to_string(key), comparable(item)} end)

  defp comparable(value) when is_list(value), do: Enum.map(value, &comparable/1)

  defp comparable(value) when is_tuple(value),
    do: value |> Tuple.to_list() |> comparable()

  defp comparable(value) when is_atom(value) and value not in [nil, true, false],
    do: Atom.to_string(value)

  defp comparable(value), do: value

  # Every field a map reads, for the view and for each of its layers.
  defp validate_map_fields(intent, indexes) do
    {layers, layers_path} = intent_list(intent, [:map_layers])

    layer_errors =
      Enum.flat_map(layers, fn
        {layer, path} when is_map(layer) -> map_field_errors(layer, "#{path}.", indexes)
        {_layer, path} -> [error(:invalid_field_reference, path, "map layer must be a map")]
      end)

    map_field_errors(intent, "", indexes) ++
      maybe_invalid_list(layer_errors, intent, layers_path, [:map_layers])
  end

  defp map_field_errors(config, path_prefix, indexes) do
    for key <- @map_field_keys,
        {_spelling, value} <- supplied_parameters(config, [key]),
        field_id = map_field_id(value),
        field_id != "",
        error <-
          validate_field_capability(
            indexes,
            field_id,
            "detail_selectable",
            :field_not_selectable,
            path_prefix <> Atom.to_string(key)
          ),
        do: error
  end

  defp map_field_id(value) when is_binary(value), do: String.trim(value)
  defp map_field_id(value) when is_atom(value), do: Atom.to_string(value)
  defp map_field_id(value), do: inspect(value)

  defp validate_selected(intent, indexes) do
    {selected, base_path} = intent_list(intent, [:selected, :select])

    Enum.flat_map(selected, fn {item, path} ->
      case selected_field_id(item) do
        nil ->
          [error(:invalid_field_reference, path, "selected item must include a field id")]

        field_id ->
          validate_field_capability(
            indexes,
            field_id,
            "detail_selectable",
            :field_not_selectable,
            path
          )
      end
    end)
    |> maybe_invalid_list(intent, base_path, [:selected, :select])
  end

  defp validate_filters(intent, indexes) do
    {filters, base_path} = intent_list(intent, [:filters])

    errors =
      Enum.flat_map(filters, fn {filter, path} ->
        field_id = filter_field_id(filter, indexes)
        comparator = comparator_id(filter)

        cond do
          not is_map(filter) ->
            [error(:invalid_filter, path, "filter item must be a map")]

          values = conflicting_values(filter, @filter_field_keys, &string_id/1) ->
            [
              error(
                :ambiguous_filter_field,
                "#{path}.field",
                "filter names more than one field",
                value: values
              )
            ]

          values = conflicting_values(filter, @comparator_keys, &comparator_value/1) ->
            [
              error(
                :ambiguous_comparator,
                "#{path}.comparator",
                "filter names more than one comparator",
                value: values
              )
            ]

          is_nil(field_id) ->
            [error(:invalid_field_reference, "#{path}.field", "filter must include a field id")]

          true ->
            validate_field_capability(
              indexes,
              field_id,
              "filterable",
              :field_not_filterable,
              "#{path}.field"
            ) ++
              validate_comparator(indexes, field_id, comparator, "#{path}.comparator")
        end
      end)

    maybe_invalid_list(errors, intent, base_path, [:filters])
  end

  defp validate_group_by(intent, indexes) do
    {group_by, base_path} = intent_list(intent, [:group_by])

    Enum.flat_map(group_by, fn {item, path} ->
      case item_field_id(item) do
        nil ->
          [error(:invalid_field_reference, path, "group_by item must include a field id")]

        field_id ->
          validate_field_capability(indexes, field_id, "groupable", :field_not_groupable, path)
      end
    end)
    |> maybe_invalid_list(intent, base_path, [:group_by])
  end

  defp validate_groupable_fields(intent, indexes, keys, item_name) do
    {items, base_path} = intent_list(intent, keys)

    Enum.flat_map(items, fn {item, path} ->
      case item_field_id(item) do
        nil ->
          [error(:invalid_field_reference, path, "#{item_name} item must include a field id")]

        field_id ->
          validate_field_capability(indexes, field_id, "groupable", :field_not_groupable, path)
      end
    end)
    |> maybe_invalid_list(intent, base_path, keys)
  end

  defp validate_metrics(intent, indexes, keys \\ [:aggregate, :aggregates, :metrics, :selected]) do
    {metrics, base_path} = intent_list(intent, keys)

    errors =
      Enum.flat_map(metrics, fn {metric, path} ->
        field_id = item_field_id(metric)
        aggregate_function = aggregate_function_id(metric)

        cond do
          is_nil(field_id) ->
            [error(:invalid_field_reference, "#{path}.field", "metric must include a field id")]

          values = conflicting_metric_functions(metric, base_path) ->
            [
              error(
                :ambiguous_aggregate_function,
                "#{path}.function",
                "metric names more than one aggregate function",
                field: string_id(field_id),
                value: values
              )
            ]

          true ->
            validate_field_capability(
              indexes,
              field_id,
              "aggregatable",
              :field_not_aggregatable,
              "#{path}.field"
            ) ++
              validate_aggregate_function(
                indexes,
                field_id,
                aggregate_function,
                "#{path}.function"
              )
        end
      end)

    maybe_invalid_list(errors, intent, base_path, keys)
  end

  # A graph's y_axis executes `function` and ignores the rest, as validation
  # does. Elsewhere `format` alone can choose what is computed.
  defp conflicting_metric_functions(_metric, "y_axis"), do: nil

  defp conflicting_metric_functions(metric, _base_path) when is_map(metric),
    do: conflicting_values(metric, @metric_function_keys, &string_id/1)

  defp conflicting_metric_functions(_metric, _base_path), do: nil

  # Column sorting (a table header click) replaces the order in every view
  # mode, so it is validated regardless of the mode-specific checks.
  defp validate_sort_by(intent, indexes), do: validate_order_by(intent, indexes, [:sort_by])

  defp validate_order_by(intent, indexes, keys \\ [:order_by, :sort]) do
    {orders, base_path} = intent_list(intent, keys)

    errors =
      Enum.flat_map(orders, fn {order, path} ->
        field_id = item_field_id(order)
        direction = sort_direction(order)

        cond do
          is_nil(field_id) ->
            [
              error(
                :invalid_field_reference,
                "#{path}.field",
                "sort item must include a field id"
              )
            ]

          direction not in @sort_directions ->
            [
              error(
                :invalid_sort_direction,
                "#{path}.direction",
                "sort direction must be asc or desc",
                value: direction,
                allowed: @sort_directions
              )
            ] ++
              validate_field_capability(
                indexes,
                field_id,
                "sortable",
                :field_not_sortable,
                "#{path}.field"
              )

          true ->
            validate_field_capability(
              indexes,
              field_id,
              "sortable",
              :field_not_sortable,
              "#{path}.field"
            )
        end
      end)

    maybe_invalid_list(errors, intent, base_path, keys)
  end

  defp validate_output_intent(intent, indexes) do
    validate_export_intent(intent, indexes) ++
      validate_published_view_intent(intent, indexes) ++
      validate_exported_view_intent(intent, indexes) ++
      validate_scheduled_export_intent(intent, indexes) ++
      validate_action_intent(intent, indexes)
  end

  defp validate_export_intent(intent, indexes) do
    case export_format(intent) do
      nil ->
        []

      format ->
        allowed_formats =
          indexes.context
          |> map_get(:exports, [])
          |> list_or_empty()
          |> Enum.map(&string_id/1)

        if format in allowed_formats do
          []
        else
          [
            error(
              :invalid_export_format,
              "export.format",
              "export format is not exposed by this contract",
              value: format,
              allowed: allowed_formats
            )
          ]
        end
    end
  end

  defp validate_published_view_intent(intent, indexes) do
    case published_view_id(intent) do
      nil ->
        []

      published_view_id ->
        case Map.fetch(indexes.published_views, published_view_id) do
          {:ok, published_view} ->
            if map_get(published_view, :disabled, false) do
              [
                error(
                  :published_view_disabled,
                  "published_view",
                  "published view is disabled by capability policy",
                  value: published_view_id
                )
              ]
            else
              []
            end

          :error ->
            [
              error(
                :invalid_published_view,
                "published_view",
                "published view is not exposed by this contract",
                value: published_view_id,
                allowed: Map.keys(indexes.published_views)
              )
            ]
        end
    end
  end

  defp validate_exported_view_intent(intent, indexes) do
    if truthy?(map_get(intent, :exported_view, false)) and
         not truthy?(map_get(indexes.context, :exported_views_enabled, false)) do
      [
        error(
          :exported_views_disabled,
          "exported_view",
          "exported views are not enabled by this contract"
        )
      ]
    else
      []
    end
  end

  defp validate_scheduled_export_intent(intent, indexes) do
    if truthy?(map_get(intent, :scheduled_export, false)) and
         not truthy?(map_get(indexes.context, :scheduled_exports_enabled, false)) do
      [
        error(
          :scheduled_exports_disabled,
          "scheduled_export",
          "scheduled exports are not enabled by this contract"
        )
      ]
    else
      []
    end
  end

  defp validate_action_intent(intent, indexes) do
    {actions, base_path} = action_intents(intent)

    errors =
      Enum.flat_map(actions, fn {action_intent, path} ->
        cond do
          not truthy?(map_get(indexes.context, :ai_actions_enabled, false)) ->
            [
              error(
                :ai_actions_disabled,
                path,
                "AI action proposals are not enabled by this contract"
              )
            ]

          not is_map(action_intent) ->
            [error(:invalid_action_intent, path, "action intent must be a map")]

          is_nil(action_intent_id(action_intent)) ->
            [
              error(
                :invalid_action_reference,
                "#{path}.id",
                "action intent must include an action id"
              )
            ]

          true ->
            validate_action_reference(action_intent, path, indexes)
        end
      end)

    maybe_invalid_list(errors, intent, base_path, [:actions])
  end

  defp action_intents(intent) do
    cond do
      map_has_key?(intent, :actions) ->
        value = map_get(intent, :actions)
        {indexed_items(value, "actions"), "actions"}

      map_has_key?(intent, :action) ->
        case map_get(intent, :action) do
          nil ->
            {[], "action"}

          action when is_binary(action) or is_atom(action) ->
            {[%{"id" => string_id(action)}, "action"], "action"}

          action ->
            [{action, "action"}] |> then(&{&1, "action"})
        end

      true ->
        {[], "actions"}
    end
  end

  defp validate_action_reference(action_intent, path, indexes) do
    action_id = action_intent_id(action_intent)

    case Map.fetch(indexes.actions, action_id) do
      {:ok, action} ->
        validate_action_available(action, action_id, path) ++
          validate_action_operation(action, action_intent, path) ++
          validate_action_inputs(action, action_intent, path)

      :error ->
        [
          error(
            :invalid_action,
            "#{path}.id",
            "action is not exposed by this contract",
            value: action_id,
            allowed: Map.keys(indexes.actions)
          )
        ]
    end
  end

  defp validate_action_available(action, action_id, path) do
    if truthy?(map_get(action, :disabled, false)) do
      decision =
        action
        |> map_get(:capability_decision, %{})
        |> map_or_empty()

      [
        error(
          :action_disabled,
          "#{path}.id",
          map_get(decision, :reason, "action is disabled by capability policy"),
          action: action_id,
          capability: map_get(action, :capability) || map_get(decision, :capability),
          capability_code: map_get(decision, :code),
          capability_decision: compact_map(decision)
        )
      ]
    else
      []
    end
  end

  defp validate_action_operation(action, action_intent, path) do
    operation = action_operation(action_intent)

    allowed_operations =
      action
      |> map_get(:allowed_ai_operations, ["propose", "preview"])
      |> list_or_empty()
      |> Enum.map(&string_id/1)

    cond do
      operation not in allowed_operations ->
        [
          error(
            :action_operation_not_allowed,
            "#{path}.operation",
            "action operation is not allowed by this contract",
            value: operation,
            allowed: allowed_operations
          )
        ]

      operation in ["apply", "execute"] and not truthy?(map_get(action, :ai_executable, false)) ->
        [
          error(
            :action_execution_not_allowed,
            "#{path}.operation",
            "AI action execution is not allowed by this contract",
            value: operation,
            allowed: allowed_operations
          )
        ]

      operation in ["apply", "execute"] and
        truthy?(map_get(action, :preview_required, true)) and
          not truthy?(map_get(action_intent, :preview_confirmed, false)) ->
        [
          error(
            :action_preview_required,
            "#{path}.preview_confirmed",
            "action execution requires an explicit preview confirmation"
          )
        ]

      operation in ["apply", "execute"] and
          not truthy?(map_get(action_intent, :human_confirmed, false)) ->
        [
          error(
            :action_confirmation_required,
            "#{path}.human_confirmed",
            "action execution requires explicit human confirmation"
          )
        ]

      true ->
        []
    end
  end

  defp validate_action_inputs(action, action_intent, path) do
    provided_inputs =
      action_intent
      |> map_get(:inputs, %{})
      |> map_or_empty()

    action
    |> map_get(:inputs, [])
    |> list_or_empty()
    |> Enum.flat_map(fn input ->
      input_id = input |> map_get(:id) |> string_id()
      required? = truthy?(map_get(input, :required, false))

      if required? and (is_nil(input_id) or not map_has_key?(provided_inputs, input_id)) do
        [
          error(
            :missing_action_input,
            "#{path}.inputs.#{input_id || "unknown"}",
            "required action input is missing",
            input: input_id
          )
        ]
      else
        []
      end
    end)
  end

  defp validate_field_capability(indexes, field_id, capability, capability_error, path) do
    case Map.fetch(indexes.fields, string_id(field_id)) do
      {:ok, field} ->
        if map_get(field, capability, false) do
          []
        else
          [
            disabled_field_error(field, capability_error, path, field_id)
          ]
        end

      :error ->
        [
          error(:invalid_field, path, "field is not exposed by this contract",
            field: string_id(field_id)
          )
        ]
    end
  end

  defp disabled_field_error(field, fallback_code, path, field_id) do
    decision =
      field
      |> map_get(:capability_decision, %{})
      |> map_or_empty()

    metadata_decision =
      field
      |> map_get(:choice_source_metadata, %{})
      |> map_or_empty()
      |> map_get(:capability_decision, %{})
      |> map_or_empty()

    choice_source_decision? =
      map_get(decision, :kind) == "choice_source" or
        map_get(metadata_decision, :kind) == "choice_source"

    code = if choice_source_decision?, do: :choice_source_disabled, else: fallback_code

    message =
      map_get(decision, :reason) ||
        map_get(metadata_decision, :reason) ||
        if(choice_source_decision?,
          do: "choice source is disabled by capability policy",
          else: "field is not allowed for this query use"
        )

    extra =
      [
        field: string_id(field_id),
        capability: map_get(decision, :capability) || map_get(metadata_decision, :capability),
        capability_code: map_get(decision, :code) || map_get(metadata_decision, :code),
        capability_decision: compact_map(decision),
        choice_source: choice_source_id(field)
      ]
      |> Enum.reject(fn {_key, value} -> is_nil(value) or value == %{} end)

    error(code, path, message, extra)
  end

  defp choice_source_id(field) do
    field
    |> map_get(:choice_source_metadata, %{})
    |> map_or_empty()
    |> map_get(:id)
    |> case do
      nil -> map_get(field, :choice_source)
      value -> value
    end
    |> string_id()
  end

  defp validate_comparator(_indexes, _field_id, nil, path) do
    [error(:missing_comparator, path, "filter must include a comparator")]
  end

  defp validate_comparator(indexes, field_id, comparator, path) do
    field = Map.get(indexes.fields, string_id(field_id), %{})

    comparators =
      field
      |> map_get(:comparators, [])
      |> list_or_empty()
      |> Enum.map(&string_id/1)

    comparator = comparator |> string_id() |> contract_comparator()

    if comparator in comparators do
      []
    else
      [
        error(:invalid_comparator, path, "comparator is not exposed for this field",
          field: string_id(field_id),
          value: comparator,
          allowed: comparators
        )
      ]
    end
  end

  defp validate_aggregate_function(_indexes, _field_id, nil, path) do
    [error(:missing_aggregate_function, path, "metric must include an aggregate function")]
  end

  defp validate_aggregate_function(indexes, field_id, aggregate_function, path) do
    field = Map.get(indexes.fields, string_id(field_id), %{})

    aggregate_functions =
      field
      |> map_get(:aggregate_functions, [])
      |> list_or_empty()
      |> Enum.map(&string_id/1)

    aggregate_function = string_id(aggregate_function)

    if aggregate_function in aggregate_functions do
      []
    else
      [
        error(
          :invalid_aggregate_function,
          path,
          "aggregate function is not exposed for this field",
          field: string_id(field_id),
          value: aggregate_function,
          allowed: aggregate_functions
        )
      ]
    end
  end

  defp intent_list(intent, keys) do
    key = Enum.find(keys, &map_has_key?(intent, &1))

    case key do
      nil ->
        {[], Atom.to_string(List.first(keys))}

      key ->
        value = map_get(intent, key)
        base_path = Atom.to_string(key)

        {indexed_items(value, base_path), base_path}
    end
  end

  defp maybe_invalid_list(errors, intent, base_path, keys) do
    key = Enum.find(keys, &map_has_key?(intent, &1))

    if key && not list_like?(map_get(intent, key)) do
      [error(:invalid_list, base_path, "intent value must be a list or map") | errors]
    else
      errors
    end
  end

  defp indexed_items(nil, _base_path), do: []

  defp indexed_items(items, base_path) when is_list(items) do
    items
    |> Enum.with_index()
    |> Enum.map(fn {item, index} -> {item, "#{base_path}.#{index}"} end)
  end

  defp indexed_items(items, base_path) when is_map(items) do
    items
    |> Enum.sort_by(fn {key, _value} -> to_string(key) end)
    |> Enum.map(fn {key, item} -> {item, "#{base_path}.#{key}"} end)
  end

  defp indexed_items(_items, _base_path), do: []

  defp list_like?(value), do: is_nil(value) or is_list(value) or is_map(value)

  defp filter_field_id(filter, indexes) when is_map(filter) do
    field_id = item_field_id(filter)

    case Map.fetch(indexes.filters, string_id(field_id)) do
      {:ok, filter_descriptor} ->
        map_get(filter_descriptor, :field) || field_id

      :error ->
        field_id
    end
  end

  defp filter_field_id(_filter, _indexes), do: nil

  # A detail column can also be a saved `{uuid, field, config}` triple.
  defp selected_field_id([_uuid, field, _config]), do: selected_field_id(field)
  defp selected_field_id({_uuid, field, _config}), do: selected_field_id(field)
  defp selected_field_id(item), do: item_field_id(item)

  defp item_field_id(value) when is_binary(value) or is_atom(value), do: string_id(value)

  defp item_field_id(value) when is_map(value) do
    map_get(value, :field) || map_get(value, :id) || map_get(value, :filter)
  end

  defp item_field_id([field | _rest]), do: field
  defp item_field_id({field, _direction}), do: field
  defp item_field_id(_value), do: nil

  defp comparator_id(filter) when is_map(filter) do
    (map_get(filter, :comparator) ||
       map_get(filter, :comp) ||
       map_get(filter, :operator) ||
       map_get(filter, :op))
    |> normalize_comparator()
  end

  defp comparator_id(_filter), do: nil

  defp comparator_value(value), do: value |> string_id() |> normalize_comparator()

  # A filter that names a field (or comparator) under more than one key could
  # be validated under one key and executed under another; refuse it.
  defp conflicting_values(map, keys, normalize) do
    keys
    |> Enum.map(&map_get(map, &1))
    |> Enum.reject(&is_nil/1)
    |> Enum.map(normalize)
    |> Enum.uniq()
    |> case do
      [_first, _second | _rest] = values -> values
      _values -> nil
    end
  end

  # The filter form's comparators (`STARTS`, `LIKE`, `IS NULL`, ...) mapped to
  # the contract's comparator ids. `NOT LIKE` stays distinct here so a filter
  # cannot name it and `contains` at once; it is checked as `contains`, which
  # has the same matching power.
  @ui_comparators %{
    "=" => "eq",
    "!=" => "neq",
    "<>" => "neq",
    ">" => "gt",
    ">=" => "gte",
    "<" => "lt",
    "<=" => "lte",
    "IN" => "in",
    "NOT IN" => "not_in",
    "STARTS" => "starts_with",
    "TEXT_PREFIX" => "starts_with",
    "ENDS" => "ends_with",
    "CONTAINS" => "contains",
    "LIKE" => "contains",
    "NOT LIKE" => "not_contains",
    "IS NULL" => "is_null",
    "IS_EMPTY" => "is_null",
    "NULL" => "is_null",
    "IS NOT NULL" => "not_null",
    "NOT_NULL" => "not_null",
    "IS_NOT_EMPTY" => "not_null",
    "BETWEEN" => "between"
  }

  defp normalize_comparator(value) when is_binary(value),
    do: Map.get(@ui_comparators, String.upcase(value), value)

  defp normalize_comparator(value), do: value

  defp contract_comparator("not_contains"), do: "contains"
  defp contract_comparator(comparator), do: comparator

  defp aggregate_function_id(metric) when is_map(metric) do
    map_get(metric, :function) ||
      map_get(metric, :aggregate_function) ||
      map_get(metric, :aggregate) ||
      map_get(metric, :format)
  end

  defp aggregate_function_id([_field, function | _rest]), do: function
  defp aggregate_function_id({_field, function}), do: function
  defp aggregate_function_id(_metric), do: nil

  defp export_format(intent) do
    case map_get(intent, :export) do
      %{} = export -> map_get(export, :format)
      value when is_binary(value) or is_atom(value) -> value
      _other -> map_get(intent, :export_format)
    end
    |> string_id()
  end

  defp published_view_id(intent) do
    case map_get(intent, :published_view) do
      %{} = published_view -> map_get(published_view, :id)
      value when is_binary(value) or is_atom(value) -> value
      _other -> map_get(intent, :published_view_id)
    end
    |> string_id()
  end

  defp action_intent_id(action_intent) when is_map(action_intent) do
    (map_get(action_intent, :id) || map_get(action_intent, :action) ||
       map_get(action_intent, :action_id))
    |> string_id()
  end

  defp action_intent_id(_action_intent), do: nil

  defp action_operation(action_intent) do
    (map_get(action_intent, :operation) || map_get(action_intent, :mode) || "propose")
    |> string_id()
    |> String.downcase()
  end

  defp sort_direction(order) when is_map(order) do
    order
    |> then(fn order ->
      map_get(order, :direction) || map_get(order, :dir) || map_get(order, :sort) || "asc"
    end)
    |> string_id()
    |> String.downcase()
  end

  defp sort_direction([_field, direction | _rest]),
    do: direction |> string_id() |> String.downcase()

  defp sort_direction({_field, direction}), do: direction |> string_id() |> String.downcase()
  defp sort_direction(_order), do: "asc"

  defp error(code, path, message, extra \\ []) do
    extra
    |> Map.new()
    |> Map.merge(%{code: code, path: path, message: message})
  end

  defp map_has_key?(map, key) when is_map(map) and is_atom(key) do
    Map.has_key?(map, key) or Map.has_key?(map, Atom.to_string(key))
  end

  defp map_has_key?(map, key) when is_map(map) and is_binary(key) do
    atom_key = existing_atom(key)

    Map.has_key?(map, key) or (atom_key && Map.has_key?(map, atom_key))
  end

  defp map_has_key?(_map, _key), do: false

  defp map_get(map, key, default \\ nil)

  defp map_get(map, key, default) when is_map(map) and is_atom(key) do
    string_key = Atom.to_string(key)

    cond do
      Map.has_key?(map, key) -> Map.get(map, key)
      Map.has_key?(map, string_key) -> Map.get(map, string_key)
      true -> default
    end
  end

  defp map_get(map, key, default) when is_map(map) and is_binary(key) do
    atom_key = existing_atom(key)

    cond do
      Map.has_key?(map, key) -> Map.get(map, key)
      atom_key && Map.has_key?(map, atom_key) -> Map.get(map, atom_key)
      true -> default
    end
  end

  defp map_get(_map, _key, default), do: default

  defp map_or_empty(value) when is_map(value), do: value
  defp map_or_empty(_value), do: %{}

  defp existing_atom(value) do
    String.to_existing_atom(value)
  rescue
    ArgumentError -> nil
  end

  defp list_or_empty(value) when is_list(value), do: value
  defp list_or_empty(_value), do: []

  defp string_id(nil), do: nil
  defp string_id(value), do: to_string(value)

  defp truthy?(value) when value in [true, "true", 1, "1"], do: true
  defp truthy?(_value), do: false

  defp compact_map(map) when is_map(map) do
    map
    |> Enum.reject(fn {_key, value} -> is_nil(value) or value == %{} or value == [] end)
    |> Map.new()
  end

  defp compact_map(_value), do: %{}
end
