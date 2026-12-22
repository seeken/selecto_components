# SelectoComponents

> **Deprecated:** `selecto_components` is a legacy UI package and is no longer
> the primary UI surface. For active development, use
> **[`selecto_views`](https://github.com/seeken/selecto_views)** for the
> Phoenix LiveView Explorer UI, or **`<selecto-explorer>`** Web Components
> (used in **[`@selecto/cloudflare`](https://github.com/seeken/selecto-cloudflare)**).

`selecto_components` provides Phoenix LiveView components for building interactive query UIs on top of `selecto`.

It is the package you use when you want users to:

- build filters visually
- apply reusable domain-owned query-library views and segments
- choose fields for detail and aggregate views
- switch between built-in result views
- save/export/share views
- email or schedule exports through host-app integrations

Published nested Experiences use `SelectoComponents.NestedExperience` to turn
an immutable consumer projection into one exact collection-editor contract.
`ActionFormModal` renders one/many child editors with stable temporary and
authoritative paths, add/edit/remove/restore/reorder/retry states, bounded lazy
pages, responsive markers, accessible controls, and exact append-only, delta,
full-set, replace-one, or link-delta normalization. The component never infers
ownership or omission behavior from submitted values. It preserves ordering,
validation, Assurance, tenant, conflict, idempotency, and output policies from
the pinned release. A whole-form **Discard** restores the initial root and
nested collection together; removing one persisted child remains a distinct,
reversible mutation intent until collective Apply.

## What It Includes

- `SelectoComponents.Explorer` as the preferred top-level exploration surface
- `SelectoComponents.Form` for query-building and view configuration
- `SelectoComponents.Results` for result rendering
- built-in views:
  - `Detail`
  - `Aggregate`
  - `Graph`
- extension-driven view support such as map views via `selecto_db_postgresql_postgis`
- exported-view, email-export, and scheduled-export integration points

## Requirements

### Unreleased selection eligibility

The source implementation supports an action's
`selection: %{eligibility_field: :eligible}` boolean root field. Detail results
preselect this as hidden row data, omit selection controls for ineligible rows,
and filter selected IDs separately for each action. Missing eligibility fails
closed; `internal: true` is a picker/display hint, not a secrecy boundary.

This is presentation only: the host must still atomically enforce mandatory
action preconditions, trusted tenant scope, capability policy, and cardinality.
The upstream Perl grouped/co-domain input controls are not yet implemented here.
Use local sibling sources to try this port; the package versions below do not
promise it. See `selecto/docs/governed-lookups.md` in the sibling core repository
for declarations and the lookup-execution boundary.

Executable coverage is in [action helpers](test/selecto_components/actions_test.exs),
[detail processing](test/selecto_components/views/detail/process_test.exs),
[detail rendering](test/selecto_components/views/detail/component_test.exs), and
[bulk actions](test/selecto_components/enhanced_table/bulk_actions_test.exs).

### Published package requirements

- Phoenix 1.7+
- Phoenix LiveView 1.1.4+ or 1.2.x
- Elixir ~> 1.18
- `selecto >= 0.5.0 and < 0.6.0`
- an adapter package such as `selecto_db_postgresql >= 0.5.0 and < 0.6.0`
- `selecto_mix >= 0.5.0 and < 0.6.0` if you want generators and installation helpers

## Installation

```elixir
def deps do
  [
    {:selecto_components, ">= 0.5.0 and < 0.6.0"},
    {:selecto, ">= 0.5.0 and < 0.6.0"},
    {:selecto_db_postgresql, ">= 0.5.0 and < 0.6.0"},
    {:selecto_mix, ">= 0.5.0 and < 0.6.0"}
  ]
end
```

## Exhaustive state-space checks

`mix selecto_components.verify --output PATH` exhaustively checks the built-in
action-visibility finite model. It checks that target decisions and host capability
policy combine monotonically: hidden outranks disabled, disabled outranks
enabled, and stricter policy cannot reveal an action.

Then run the recommended integration task:

```bash
mix deps.get
mix selecto.components.integrate
mix assets.build
```

That wires:

- colocated SelectoComponents hooks into your LiveSocket config
- Tailwind `@source` coverage for component templates

## Minimal Usage

`SelectoComponents.Explorer` is now the preferred render surface.

Current migration note:

- use `SelectoComponents.Form` in the parent LiveView for the existing event-handler and `get_initial_state/2` compatibility path
- render `SelectoComponents.Explorer` instead of rendering `Form` and `Results` separately

```elixir
defmodule MyAppWeb.ProductLive do
  use MyAppWeb, :live_view
  use SelectoComponents.Form

  alias MyApp.SelectoDomains.ProductDomain
  alias MyApp.Repo

  def mount(_params, _session, socket) do
    selecto = ProductDomain.new(Repo)

    views = [
      {:detail, SelectoComponents.Views.Detail, "Detail", %{}},
      {:aggregate, SelectoComponents.Views.Aggregate, "Aggregate", %{}},
      {:graph, SelectoComponents.Views.Graph, "Graph", %{}}
    ]

    {:ok, assign(socket, get_initial_state(views, selecto))}
  end

  def render(assigns) do
    ~H"""
    <.live_component module={SelectoComponents.Explorer} id="product-explorer" {assigns} />
    """
  end
end
```

## Config-Driven Explorer

You can also hand `Explorer` a smaller config struct while keeping the current parent LiveView compatibility boot path:

```elixir
config = %SelectoComponents.Explorer.Config{
  id: "products",
  selecto: ProductDomain.new(Repo),
  views: [
    SelectoComponents.Views.spec(:detail, SelectoComponents.Views.Detail, "Detail", %{}),
    SelectoComponents.Views.spec(:aggregate, SelectoComponents.Views.Aggregate, "Aggregate", %{}),
    SelectoComponents.Views.spec(:graph, SelectoComponents.Views.Graph, "Graph", %{})
  ],
  title: "Products Explorer",
  presentation: %{timezone: "America/New_York"}
}
```

The current runtime still expects the parent LiveView to own state/event setup. `Explorer.Config` is the first host-facing config seam, not a full replacement for that compatibility path yet.

## Query Library

When the configured Selecto domain declares `query_library` views or segments,
the form adds a Query Library tab automatically. Selecting a named view seeds
its projection and ordering into the Detail builder, where the resulting fields
and sort order remain editable. The view's named segments and any additional
selected segments remain active as governed constraints alongside visual
filters.

Typed parameters are rendered from the segment definitions and normalized by
Selecto before query execution. The complete selection—view, additional
segments, and parameter values—round-trips through LiveView state, normal URL
parameters, and saved views. In private query-state mode it remains in the
LiveView/form payload instead of the browser URL.

Projection associations are flattened to the component builder's dotted field
paths (for example, `items.name`). Query-library `capability` values are shown
as metadata only; host authorization and database row-level security remain
separate enforcement boundaries.

## Common Add-Ons

You can start from `Explorer` and progressively add host-app integrations.

Compatibility note:

- `Form` + `Results` still work
- new docs/examples should prefer `Explorer`

### Saved Views

Use a host module that persists saved views and assign it to the LiveView.

Typical generation path:

```bash
mix selecto.gen.saved_views MyApp.SavedView MyApp.SavedViewContext
```

### Exported Views

Use `SelectoComponents.ExportedViews` when you want signed iframe/embed snapshots of current views.

Exported views and scheduled exports save the row scope of the host's Selecto
and reapply it on every run. If that scope cannot be saved, the export is not
created. A snapshot without a scope, such as one saved by an earlier version, is
refused and has to be recreated. When an export has a `tenant_context` but the
domain has no `tenant_field`, the runtime provider must confirm the tenant its
connection belongs to by returning `metadata: %{tenant_id: id}`.

### Bounded grids and paired selection

Aggregate grids use two visible axes and one measure, without SQL rollup.
They request at most 10,001 grouped rows by default and reject oversized
results instead of displaying a truncated matrix. Host configuration
`config :selecto_components, :max_grid_result_cells, 10_000` accepts limits
from 100 through 100,000; an explicit execution `view_meta.max_grid_result_cells`
overrides it. The dense axis
product is checked before rendering or export expansion.

Row, column and cell selection supports up to 50 alternatives. Each cell is
an AND pair inside an OR union, appended to existing filters. Server-signed
axis tokens bind values to the current execution; stale, forged or oversized
selections fail closed. Drilldown creates ordinary editable Detail filters.
Grouping configuration is retained and opaque host runtime connections are
reused rather than interpreted as fresh connection options.

LiveView materialized exports are limited to 10,000 rows and 100,000 cells.
This component exporter is not the cursor-streaming SPA API exporter.
For larger flat exports, use a host endpoint with a streaming adapter and the
SPA API export controller, with explicit authorization and resource budgets.

Native browser verification is available in the sibling React repository as
`node scripts/verify_liveview_grid.mjs`. Build the SQLite demo's assets first
and run React's isolated `scripts/start_e2e_host.sh`; the native route uses
`http://localhost:4191` to satisfy Phoenix's origin check. This script drives
LiveView controls directly, not the SPA query API.

### Email And Scheduled Exports

Assign these modules when you want the Export tab to send or manage exports:

```elixir
assign(socket,
  export_delivery_module: MyApp.ExportDelivery,
  scheduled_export_module: MyApp.ScheduledExports,
  scheduled_export_context: scoped_context
)
```

The host app owns actual delivery and scheduling. `selecto_components` stays scheduler-neutral.

### Security-sensitive runtime options

Domains whose filters may contain sensitive values can disable browser query
state:

```elixir
domain = %{
  name: "Patients",
  components: %{query_params: false},
  source: %{...},
  schemas: %{},
  joins: %{}
}
```

With this policy, apply, pagination, sorting, drill-down, and saved-view
transitions patch only the LiveView path. Inbound query state is ignored and
removed from the address bar. State remains in the LiveView process and form
events; a reload returns to domain defaults unless the host restores an
explicit saved view. This reduces disclosure through history, logs, referrers,
and copied links, but hosts must still use TLS and avoid logging sensitive event
payloads.

Map tile and image-overlay URLs are limited to HTTPS, same-origin paths, and an
explicit host allowlist. OpenStreetMap's default tile host is allowed by default;
add application-specific hosts in runtime configuration:

```elixir
config :selecto_components,
  allowed_map_url_hosts: ["tiles.example.com", "*.maps.example.com"]
```

Performance metrics retain only a SHA-256 query fingerprint by default. Raw SQL
capture is an explicit operational opt-in:

```elixir
config :selecto_components, capture_metrics_query_text: true
```

Recommended execution model: use Oban (or another worker system) to run due scheduled exports via `SelectoComponents.ScheduledExports.Service.run_scheduled_export/3`.

### Extension Views

Map views and other extension-provided view systems are merged from domain extensions rather than hard-coded into the package.

## Query Contracts

`SelectoComponents.QueryContract.build/1` returns the constrained
`Selecto.Domain.query_contract/1` projection for Components-facing tooling. It
accepts an authored domain, a normalized domain, or a configured Selecto struct
without changing the existing Explorer/Form runtime path.

Use `SelectoComponents.QueryContract.json_document/1` or `encode_json/2` when a
consumer needs a `query_contract.json`-ready artifact with string keys and
JSON-compatible values. Pass `query_contract_url` and `query_guide_url` to add
discovery links for tools that need to move between the JSON contract and its
Markdown guide. The JSON and Markdown Plugs also emit HTTP `Link` headers for
the same pair of artifacts, plus byte-accurate `ETag` headers with
`If-None-Match` support for conditional GETs.

Use `SelectoComponents.QueryContract.validate_intent/2` to check a generated
detail, aggregate, or graph query intent against a query contract before handing
it to runtime query code. Host apps can also mount
`SelectoComponents.QueryContract.IntentValidator.Plug` to expose the same
validation over an HTTP POST endpoint.

Host apps can mount `SelectoComponents.QueryContract.Plug` for a small JSON
endpoint:

```elixir
forward "/selecto/orders/query-contract.json",
        SelectoComponents.QueryContract.Plug,
        registry: MyApp.SelectoDomains.Orders,
        domain_id: MyApp.SelectoDomains.Orders.domain_id(),
        registry_context: &MyAppWeb.SelectoDomainContext.from_conn/1
```

The plug also retains direct `:domain` and function `:resolver` modes for
compatibility. Registry mode is recommended at request boundaries: the client
selects only an opaque id, while server-owned context controls whether the
registry returns its validated domain.

For the full host integration path, including generated action forms,
capability policy, choice-source diagnostics, exported views, scheduled exports,
and reload/result semantics, see `docs/developer_integration_guide.md`.

## Generated Domain Action Forms

Domains can expose write-contract actions under `:actions`. Selecto Components
projects those actions into the existing row-action modal path with generated
ids like `domain_action_form_archive`. A detail view can select one of those ids
as `row_click_action`; clicking a row opens `SelectoComponents.Modal.ActionFormModal`
with the normalized action metadata, target row, inputs, confirmation state, and
preview/apply request template.

The modal does not execute writes directly. The host LiveView handles
`{:selecto_action_form_submit, payload}` and calls its own preview/apply
adapter, usually through `SelectoComponents.ActionFormHost.handle_submit/3`.
After a successful apply, the host should refresh the active Selecto query so
the row state reflects the write result.

Bulk-scoped domain actions can be projected separately with
`SelectoComponents.Actions.bulk_actions/2`. That helper returns the same
live-component payload shape as generated row action forms, but defaults the
target template to selected row ids.

`SelectoComponents.EnhancedTable.BulkActions` can receive `:action_contract`,
`:write_contract`, `:domain`, or `:selecto` assigns. Bulk-scoped domain actions
from that contract are added to the bulk menu as generated action forms; opening
one sends the same detail-modal event with `target.ids` set to the current
selection.

The older explicit `actions:` bulk-action API has been removed before 1.0. New
bulk actions should be expressed in the domain action contract.

### Action DSL Shape

An action is host-owned metadata in the Selecto domain. The execution contract
can use static values, or reference normalized form inputs with `{:input, id}`:

```elixir
defaction(:set_estimate, %{
  id: :set_estimate,
  label: "Set estimate",
  type: :update,
  scope: :row,
  target: :work_item,
  capability: "work_items.estimation",
  inputs: %{
    estimate_hours: %{type: :integer, label: "Estimate hours", required: true, min: 0}
  },
  confirmation: %{required: false, destructive: false},
  execution: %{
    kind: :updato,
    operation: :update,
    set: %{estimate_hours: {:input, :estimate_hours}}
  },
  links: %{
    preview: "/api/v1/updato/work-items/actions/set_estimate/preview",
    apply: "/api/v1/updato/work-items/actions/set_estimate/apply"
  }
})
```

The generated modal builds this request shape and sends it to the parent
LiveView:

```elixir
%{
  intent: "apply",
  action_id: "set_estimate",
  action_label: "Set estimate",
  action_scope: "row",
  action_operation: "update",
  capability: "work_items.estimation",
  target: %{"id" => 42},
  inputs: %{"estimate_hours" => "8"},
  confirmation_required?: false,
  endpoints: %{
    "preview" => %{"href" => "/api/v1/updato/work-items/actions/set_estimate/preview"},
    "apply" => %{"href" => "/api/v1/updato/work-items/actions/set_estimate/apply"}
  },
  request: %{
    "action" => "set_estimate",
    "target" => %{"id" => 42},
    "inputs" => %{"estimate_hours" => "8"},
    "confirmed" => false
  }
}
```

The host should treat this as an intent, not as permission to write directly.
Typical host responsibilities are:

- Re-check target-aware action availability before showing the modal.
- Preview/apply through a server-owned adapter.
- Normalize and whitelist writable fields in that adapter.
- Refresh the active Selecto query and close or reset the modal after apply.
- Use flash/error messages for the result surface the host wants.

## Native Template Hosts

`SelectoComponents.TemplateHost` owns a compiled template runtime inside an
authenticated LiveView. It mounts pure state, normalizes declared browser events,
starts authorized source effects through supported LiveView async tasks, and rejects
stale completions through the portable reducer.

Hosts that want ordinary HEEx markup can call `TemplateHost.native_model/1`. The
returned `selecto.template.native-heex-model.v1` map contains current input/state,
projected source rows, stable runtime identity, and compiled component-event
descriptors. It excludes the manifest, socket, repository, database connection, and
host authorization. The LiveView still derives actor and tenant scope from its trusted
session and attaches fresh authority whenever it executes a source effect.

For a root source with a supported stable order and no offset-page declaration,
the host can request its initial read with `root_cursor: :first`. After that
read completes, `TemplateHost.root_cursor/5` issues an opaque control from the
current socket snapshot and fresh host scope. On a click, pass only that token
to `TemplateHost.start_root_page/6`; forward the resulting async completion to
`TemplateHost.handle_async/3`. The runner reauthorizes before native keyset
execution and commits the result only if the source generation, state revision,
root position, and page counter still match. The scope and signing secret stay
server-side. A connected example is in
`test/selecto_components/template_root_page_live_test.exs`.

## Custom View Systems

`selecto_components` supports external view packages through `SelectoComponents.Views.System`.

That is the contract used when you want to publish a package like:

- `selecto_components_view_<slug>`

and register it into a host LiveView with `SelectoComponents.Views.spec/4`.

## Status

The opt-in [native connected LiveView adversarial suite](integration/adversarial/README.md)
checks real PostgreSQL rows and rendered grid cells through form, URL, paging,
sorting, and host-scope changes. Its documentation includes exact commands and
coverage boundaries.

Current `0.4.x` scope:

- core query UI flows are usable but still alpha
- exported views, one-off email export, and scheduled export management are available
- custom and extension view support exists, but host apps still own persistence and delivery concerns
- advanced graph/dashboard integrations still need real-world hardening

## Demos And Tutorials

- `selecto_livebooks`
- `selecto_northwind`
- hosted demo: `testselecto.fly.dev`
- runnable example app: `selecto_example`
