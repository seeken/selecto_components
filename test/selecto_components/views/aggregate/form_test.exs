defmodule SelectoComponents.Views.Aggregate.FormTest do
  use ExUnit.Case, async: true

  import Phoenix.Component, only: [live_component: 1, sigil_H: 2]
  import Phoenix.LiveViewTest, only: [render_component: 2]

  alias SelectoComponents.Views.Aggregate.Aggregate.Config
  alias SelectoComponents.Views.Aggregate.Form
  alias SelectoComponents.Views.Aggregate.GroupByConfig

  test "namespaces copied Aggregate and Graph item component identities" do
    domain = %{
      name: "AggregateFormIdentityTest",
      source: %{
        source_table: "items",
        primary_key: :id,
        fields: [:id, :status],
        redact_fields: [],
        columns: %{
          id: %{type: :integer, name: "ID", colid: :id},
          status: %{type: :string, name: "Status", colid: :status}
        },
        associations: %{}
      },
      schemas: %{},
      joins: %{}
    }

    shared_group_id = "d014afd6-4a5d-4bfe-8daa-7f139548cec6"
    shared_aggregate_id = "copied-aggregate-id"

    view_config = %{
      views: %{
        aggregate: %{
          group_by: [{shared_group_id, "status", %{"format" => "default"}}],
          aggregate: [{shared_aggregate_id, "id", %{"format" => "count"}}]
        },
        graph: %{
          group_by: [{shared_group_id, "status", %{"format" => "default"}}],
          aggregate: [{shared_aggregate_id, "id", %{"format" => "count"}}]
        }
      }
    }

    html =
      render_component(
        fn assigns ->
          ~H"""
          <.live_component
            module={Form}
            id="aggregate-analytic-form"
            columns={@columns}
            view={@aggregate_view}
            selecto={@selecto}
            view_config={@view_config}
          />
          <.live_component
            module={Form}
            id="graph-analytic-form"
            columns={@columns}
            view={@graph_view}
            selecto={@selecto}
            view_config={@view_config}
            state_view_key={:graph}
            query_only={true}
            group_param="graph_group_by"
            aggregate_param="graph_aggregate"
          />
          """
        end,
        %{
          columns: [{:id, "ID", :integer}, {:status, "Status", :string}],
          aggregate_view: {:aggregate, SelectoComponents.Views.Aggregate, "Aggregate", %{}},
          graph_view: {:graph, SelectoComponents.Views.Graph, "Graph", %{}},
          selecto: Selecto.configure!(domain, nil),
          view_config: view_config
        }
      )

    assert html =~ "group_by[#{shared_group_id}][field]"
    assert html =~ "graph_group_by[#{shared_group_id}][field]"
    assert html =~ "aggregate[#{shared_aggregate_id}][field]"
    assert html =~ "graph_aggregate[#{shared_aggregate_id}][field]"
  end

  test "section summary lists selected group-by field names" do
    domain = %{
      name: "AggregateFormTest",
      source: %{
        source_table: "items",
        primary_key: :id,
        fields: [:id, :category],
        redact_fields: [],
        columns: %{
          id: %{type: :integer, name: "ID", colid: :id},
          category: %{type: :string, name: "Category", colid: :category}
        },
        associations: %{}
      },
      schemas: %{},
      joins: %{}
    }

    html =
      render_component(Form, %{
        id: "aggregate-form-group-summary-test",
        columns: [{:id, "ID", :integer}, {:category, "Category", :string}],
        view: {:aggregate, SelectoComponents.Views.Aggregate, "Aggregate", %{}},
        selecto: Selecto.configure!(domain, nil),
        view_config: %{
          views: %{
            aggregate: %{
              group_by: [
                {"group-1", "category", %{}},
                {"group-2", "id", %{}}
              ],
              aggregate: [],
              per_page: "30"
            }
          }
        }
      })

    assert html =~ "Category, ID"
    refute html =~ "2 fields"
  end

  test "renders copy to graph action in the meta panel when graph view is available" do
    domain = %{
      name: "AggregateFormTest",
      source: %{
        source_table: "items",
        primary_key: :id,
        fields: [:id],
        redact_fields: [],
        columns: %{
          id: %{type: :integer, name: "ID", colid: :id}
        },
        associations: %{}
      },
      schemas: %{},
      joins: %{}
    }

    html =
      render_component(Form, %{
        id: "aggregate-form-graph-copy-test",
        columns: [{:id, "ID", :integer}],
        view: {:aggregate, SelectoComponents.Views.Aggregate, "Aggregate", %{}},
        selecto: Selecto.configure!(domain, nil),
        graph_view_available?: true,
        view_config: %{
          views: %{
            aggregate: %{
              group_by: [],
              aggregate: [],
              per_page: "30"
            }
          }
        }
      })

    assert html =~ ~s(id="copy-aggregate-to-graph")
    assert html =~ "Build Graph From Aggregate"
    assert html =~ ~s(data-copy-aggregate-to-graph)
    refute html =~ "CopyAggregateToGraph"
  end

  test "shows the implied aggregate format in the selected item summary" do
    domain = %{
      name: "AggregateFormTest",
      source: %{
        source_table: "items",
        primary_key: :id,
        fields: [:id],
        redact_fields: [],
        columns: %{
          id: %{type: :integer, name: "ID", colid: :id}
        },
        associations: %{}
      },
      schemas: %{},
      joins: %{}
    }

    html =
      render_component(Form, %{
        id: "aggregate-form-test",
        columns: [{:id, "ID", :integer}],
        view: {:aggregate, SelectoComponents.Views.Aggregate, "Aggregate", %{}},
        selecto: Selecto.configure!(domain, nil),
        view_config: %{
          views: %{
            aggregate: %{
              group_by: [],
              aggregate: [{"agg-1", "id", %{}}],
              per_page: "30"
            }
          }
        }
      })

    assert html =~ "Count"
    refute html =~ ~s(text-base-content/60">Default</span>)
  end

  test "shows count distinct in aggregate summaries" do
    domain = %{
      name: "AggregateFormTest",
      source: %{
        source_table: "items",
        primary_key: :id,
        fields: [:id],
        redact_fields: [],
        columns: %{
          id: %{type: :integer, name: "ID", colid: :id}
        },
        associations: %{}
      },
      schemas: %{},
      joins: %{}
    }

    html =
      render_component(Form, %{
        id: "aggregate-form-distinct-test",
        columns: [{:id, "ID", :integer}],
        view: {:aggregate, SelectoComponents.Views.Aggregate, "Aggregate", %{}},
        selecto: Selecto.configure!(domain, nil),
        view_config: %{
          views: %{
            aggregate: %{
              group_by: [],
              aggregate: [{"agg-1", "id", %{"format" => "count_distinct"}}],
              per_page: "30"
            }
          }
        }
      })

    assert html =~ "Count Distinct"
  end

  test "shows count distinct as an aggregate option label" do
    domain = %{
      name: "AggregateFormTest",
      source: %{
        source_table: "items",
        primary_key: :id,
        fields: [:id],
        redact_fields: [],
        columns: %{
          id: %{type: :integer, name: "ID", colid: :id}
        },
        associations: %{}
      },
      schemas: %{},
      joins: %{}
    }

    html =
      render_component(Form, %{
        id: "aggregate-form-option-test",
        columns: [{:id, "ID", :integer}],
        view: {:aggregate, SelectoComponents.Views.Aggregate, "Aggregate", %{}},
        selecto: Selecto.configure!(domain, nil),
        view_config: %{
          views: %{
            aggregate: %{
              group_by: [],
              aggregate: [{"agg-1", "id", %{}}],
              per_page: "30"
            }
          }
        }
      })

    assert html =~ "Count Distinct"
  end

  test "excludes component and link fields from aggregate available pickers" do
    domain = %{
      name: "AggregateFormTest",
      source: %{
        source_table: "items",
        primary_key: :id,
        fields: [:id],
        redact_fields: [],
        columns: %{
          id: %{type: :integer, name: "ID", colid: :id}
        },
        associations: %{}
      },
      schemas: %{},
      joins: %{}
    }

    html =
      render_component(Form, %{
        id: "aggregate-form-available-filter-test",
        columns: [
          {:id, "Actor: Actor id", %{type: :integer}},
          {:actor_card, "Actor Card", %{type: :component, format: :component}},
          {:film_link, "Film Link", %{type: :link, format: :link}}
        ],
        view: {:aggregate, SelectoComponents.Views.Aggregate, "Aggregate", %{}},
        selecto: Selecto.configure!(domain, nil),
        view_config: %{
          views: %{
            aggregate: %{
              group_by: [],
              aggregate: [],
              per_page: "30"
            }
          }
        }
      })

    assert html =~ "Actor id"
    refute html =~ "Actor Card"
    refute html =~ "Film Link"
    refute html =~ ~s(data-item-id="actor_card")
    refute html =~ ~s(data-item-id="film_link")
  end

  test "omits default group by format from the selected item summary" do
    domain = %{
      name: "AggregateFormTest",
      source: %{
        source_table: "items",
        primary_key: :id,
        fields: [:status],
        redact_fields: [],
        columns: %{
          status: %{type: :string, name: "Status", colid: :status}
        },
        associations: %{}
      },
      schemas: %{},
      joins: %{}
    }

    html =
      render_component(Form, %{
        id: "aggregate-form-group-default-test",
        columns: [{:status, "Status", :string}],
        view: {:aggregate, SelectoComponents.Views.Aggregate, "Aggregate", %{}},
        selecto: Selecto.configure!(domain, nil),
        view_config: %{
          views: %{
            aggregate: %{
              group_by: [{"group-1", "status", %{"format" => "default"}}],
              aggregate: [],
              per_page: "30"
            }
          }
        }
      })

    refute html =~ ~s(text-base-content/60">Default</span>)
    refute html =~ ~s(text-base-content/60">default</span>)
  end

  test "datetime group by config shows year bucket options without aggregate-only formats" do
    html =
      render_component(GroupByConfig, %{
        id: "group-by-datetime-options",
        col: %{type: :utc_datetime, name: "Created At", colid: :created_at},
        uuid: "group-by-datetime-options",
        item: "created_at",
        columns: [{:created_at, "Created At", :utc_datetime}],
        fieldname: "group_by",
        prefix: "group_by[g0]",
        config: %{"format" => "year_buckets"}
      })

    assert html =~ "Year Buckets"
    assert html =~ "Bucket Ranges"
    assert html =~ "*/5 or 2020-2024"
    refute html =~ "True Count"
    refute html =~ "False Count"
    refute html =~ "Count Distinct"
  end

  test "datetime atom group by config shows date bucket options" do
    html =
      render_component(GroupByConfig, %{
        id: "group-by-datetime-atom-options",
        col: %{type: :datetime, name: "Attendance Created", colid: :attendance_created},
        uuid: "group-by-datetime-atom-options",
        item: "attendance_created",
        columns: [{:attendance_created, "Attendance Created", :datetime}],
        fieldname: "group_by",
        prefix: "group_by[g0]",
        config: %{"format" => "year_buckets"}
      })

    assert html =~ "Year Buckets"
    assert html =~ "Bucket Ranges"
    assert html =~ "*/5 or 2020-2024"
    refute html =~ "True Count"
    refute html =~ "False Count"
    refute html =~ "Count Distinct"
  end

  test "group by form shows link controls between adjacent selected items" do
    domain = %{
      name: "AggregateFormTest",
      source: %{
        source_table: "items",
        primary_key: :id,
        fields: [:city, :state],
        redact_fields: [],
        columns: %{
          city: %{type: :string, name: "City", colid: :city},
          state: %{type: :string, name: "State", colid: :state}
        },
        associations: %{}
      },
      schemas: %{},
      joins: %{}
    }

    html =
      render_component(Form, %{
        id: "aggregate-form-group-link-test",
        columns: [{:city, "City", :string}, {:state, "State", :string}],
        view: {:aggregate, SelectoComponents.Views.Aggregate, "Aggregate", %{}},
        selecto: Selecto.configure!(domain, nil),
        view_config: %{
          views: %{
            aggregate: %{
              group_by: [
                {"group-1", "city", %{"format" => "default", "linked_to_next" => true}},
                {"group-2", "state", %{"format" => "default"}}
              ],
              aggregate: [],
              per_page: "30"
            }
          }
        }
      })

    assert html =~
             ~r/<input[^>]+type="hidden"[^>]+name="group_by\[group-1\]\[linked_to_next\]"[^>]+value="false"/

    assert html =~
             ~r/<input[^>]+id="group-by-link-group-1-group-2-on"[^>]+name="group_by\[group-1\]\[linked_to_next\]"[^>]+checked/

    refute html =~ ~s(id="group-by-link-group-2-group-)
  end

  test "aggregate config uses themed labels and checkbox surfaces" do
    html =
      render_component(Config, %{
        id: "aggregate-config-themed",
        col: %{type: :integer, name: "Total", colid: :total},
        uuid: "aggregate-config-themed",
        item: "total",
        columns: [{:total, "Total", :integer}],
        prefix: "aggregate[a0]",
        config: %{"format" => "sum", "ignore_nulls_in_sum" => true}
      })

    assert html =~ "Name:"
    assert html =~ "Alias:"
    assert html =~ "Options:"
    assert html =~ "Treat NULL as 0 in Sum"
    assert html =~ "sc-input"
    assert html =~ "sc-select"
  end
end
