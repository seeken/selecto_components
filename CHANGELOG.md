

## Unreleased

- Use explicit native selection replacement for complete query projections with
  Selecto 0.6.0; keep filters, required predicates and trusted tenant scope.
CHANGES
=======

Unreleased
----------

- **Security:** a column with a `capability` is offered and read only if the
  Selecto of the page was configured with it (`capabilities: [...]`). An
  export keeps the list of the page that made it.
- **Security, action required:** exported views and scheduled exports now save
  the host's row scope (tenant, required filters, host filters, policy) and
  reapply it on every run. Exports saved by earlier versions have no scope and
  are refused, as are their cached results: recreate them. Creating an export
  fails when the scope cannot be saved (retargets, set operations, functions,
  nested queries). A `tenant_context` is enforced on the domain's
  `tenant_field`; a domain without one needs a runtime provider that returns
  `metadata: %{tenant_id: id}` for the tenant its connection belongs to.
- **Security:** the intent validator refuses parameter aliases that disagree
  (`select`/`selected`, `metrics`/`aggregate`, `sort`/`order_by`), and
  validates graph `color_by` and every map field, per layer too.
- **Security:** filter validation and execution share one section predicate. A
  row flagged `is_section` that is not a well-formed section is refused.
- **Security:** map popups and track arrows are built as DOM text, map colors
  must be complete hex, `rgb()`, `hsl()` or named colors, and the map
  attribution comes only from the domain or view options. The Attribution
  input and URL parameter are gone.
- **Security:** detail queries select the primary key as a hidden column when
  bulk actions are defined, and only it identifies a row. Rows without it, or
  with a composite key, cannot be selected.
- **Security:** lookup, star and tag filter options are read through the
  host-scoped Selecto. When it cannot be applied (no join to the lookup table,
  or a raw `query_where`), the filter has no options.
- **Security:** row links and iframe URLs refuse whitespace, control characters
  and backslashes. Map queries are limited to `max_points`, at most 10,000.
  Exported views refuse invalid IP allowlist entries on save, and an allowlist
  is open only when it is blank.
- The canonical action telemetry event keeps its action fields.
- Execution plans record the host-assigned Selecto's filters as host scope
  (`Selecto.Tenant.mark_host_scope/1`) before any user filter or segment, so
  on MySQL and MariaDB a host site pin or tenantless scope compares exactly.
  User filters keep the collated comparison. Requires a selecto that has
  `Selecto.Tenant.mark_host_scope/1`.
- `TemplateRenderer` renders portable form views (`form_view`,
  `form_control`, `form_rows`, `form_add`, `form_remove`) from the snapshot's
  `"forms"` drafts through `controls` and `form_actions` registry callbacks.
  A missing draft renders nothing; deleted rows are skipped.
- Added hidden selection-eligibility fields, per-action selected-ID filtering,
  and rejection of ineligible or non-visible row selection. Mutation guards
  remain mandatory; grouped/co-domain action input controls are not yet ported.
- Execution plans now start from the Selecto the host assigned instead of
  reconfiguring the domain, so host `Selecto.filter` scope, required filters,
  tenant scope and strict policy mode apply to every run. Result page caches
  include the row scope.
- The LiveView validates the filter keys that execute (`filter`, `comp`) and
  column sorting (`sort_column`) against the query contract. The intent
  validator rejects filters that name several fields or comparators and checks
  a mode-independent `sort_by` intent.
- Capped detail page sizes (`:detail_max_per_page`, default 1,000) and
  `max_rows` (`:detail_max_rows_cap`, default 100,000, which `"all"` now
  resolves to). Aggregate `aggregate_per_page: "all"` fetches at most
  `:aggregate_max_rows_cap` rows (default 100,000).
- Map tile and overlay URLs reject backslashes, control characters and their
  percent-encoded forms; relative URLs must resolve on the page's origin.
- Detail column headers offer sorting only for contract-sortable fields.
- Contains, begins-with, ends-with and does-not-contain filters use Selecto's
  literal text operators (`LIKE ... ESCAPE '!'`), so `%`, `_`, `[` and `\`
  match literally on every database. Normalized prefix filters refuse those
  characters. Requires the Selecto release that adds `{:ends_with, value}`
  and `Selecto.Error.from_driver/2`.
- `SelectoComponents.Router` no longer accepts raw `like` /
  `case_insensitive_like` patterns; use `contains`, `starts_with` or
  `ends_with`. Unknown comparators are rejected instead of becoming equality
  filters.
- The intent validator maps the filter form's comparators (`STARTS`,
  `TEXT_PREFIX`, `ENDS`, `CONTAINS`, `LIKE`, `NOT LIKE`, the null/empty
  variants and `BETWEEN`) to contract comparators and checks them against the
  field's allowed comparators, so these filters run again in the LiveView.
- Database failures render a fixed message per failure kind; constraint,
  column and table names and the database's own message are not shown, and
  raw count-query errors are sanitized like Selecto's executor errors.
- `Form.dev_mode?/0` follows `SelectoComponents.Env`: an unset `MIX_ENV` or an
  unrecognized `:environment` value sanitizes errors.
- Filter sections are expanded at most once when building and rendering
  filters, so cyclic or repeated section references are refused.

V 0.5.0 - Adapter-Neutral Runtime and Query Library Integration
----------------------------------------------------------------

- Added a domain-driven Query Library form tab for named views, additional
  segments, metadata, and typed segment parameters.
- Materialized named projections and orderings into editable Detail state while
  retaining named segments as governed constraints alongside visual filters.
- Preserved query-library selections through LiveView state, URL parameters,
  and saved-view serialization.
- Added domain-selected `components.query_params: false` private state mode;
  query applies, pagination, drill-downs, and saved-view transitions remain in
  LiveView state while generated URLs stay path-only and inbound URL state is
  ignored.
- Removed automatic query-source retargeting. Joined selections now retain
  their qualifiers, and applications can opt in through `Selecto.retarget/3`.
- Removed Postgrex fallbacks, PostgreSQL SQLSTATE/type handling, `$N`
  placeholder assumptions, and the `postgrex_opts` execution field.
- Routed reads through explicit Selecto runtime providers and normalized
  adapter results/errors.
- Removed debug-time SQL interpolation and dialect token rewriting; Components
  now copies adapter-rendered parameterized SQL and lists values separately.
- Replaced raw date/time, text-normalization, and bucket SQL with typed Selecto
  intent; Components no longer emits PostgreSQL casts, intervals, functions,
  or case-insensitive operators.
- Added trusted domain-registry resolution for query-contract, guide,
  intent-validation, and choice-source request boundaries. Opaque client domain
  ids resolve with server-owned context while registry provenance remains
  protected from request-supplied options.
- Raised the Selecto package baseline to `0.5.0` and added a blocking
  PostgreSQL production-boundary gate.
- Widened Phoenix LiveView compatibility to include the 1.2 series used by
  current Phoenix 1.8 applications.
- Replaced the Timex-only timezone check with `Tzdata.zone_exists?/1`, avoiding
  Timex's incompatible pre-1.0 Gettext constraint in current Phoenix apps.

V 0.4.13 - Fail-Closed LiveView Query and Action Boundaries
-----------------------------------------------------------

- Dropped undeclared action inputs and denied missing or unknown capability
  decisions before action requests can reach the host application.
- Enforced query-contract field ACLs and strict filter compilation on the
  LiveView execution path so invalid restrictive filters cannot widen results.
- Rejected unconfirmed applies, unknown detail sort fields, and unsafe raw date
  identifiers before constructing an execution plan.
- Restricted map tiles and image overlays to HTTPS or same-origin URLs on an
  explicit host allowlist.
- Replaced retained metrics SQL with SHA-256 fingerprints by default while
  keeping raw query capture as an explicit operational opt-in.

V 0.4.12 - Aggregate-backed Graph Configuration
------------------------------------------------

- Rebuilt Graph configuration on the same Group By and Aggregates controls and
  query pipeline as Aggregate View, leaving Graph to describe only visual
  mapping.
- Derived Aggregate and Graph defaults from column-local `default_grouping`
  and `default_aggregate` hints while preserving explicit domain-level defaults
  as overrides.
- Added automatic chart selection, series mapping, stacking, scatter datasets,
  per-measure mark/color/axis overrides, and compatible multi-axis defaults.
- Migrated legacy Graph URL and saved-view state at the boundary while storing
  new views as `group_by`, `aggregate`, and `visual` state.
- Updated the packaged Selecto baseline to `>= 0.4.10` and bumped the package
  version to `0.4.12`.

V 0.4.11
--------

- Added variant-aware domain action forms that show only the active variant's
  fields while preserving planner-owned conditional validation.
- Added structured collection editors with add, remove, reorder, nested field
  validation, enum and boolean controls, and stable client ordering metadata.
- Removed redundant confirmation steps for actions that already require an
  explicit Apply submission and moved authorization/read-only explanations to
  the top of unavailable forms.
- Fixed action-result returning validation and preserved fail-closed behavior
  for unsupported collection execution paths.
- Bump package version to `0.4.11`.

V 0.4.10
--------

- Removed residual whitelist-based runtime atom creation; allowed string keys
  now resolve directly to their pre-existing atom values.
- Aggregate client-row limits can now be supplied per view through
  `:aggregate_max_client_rows` metadata instead of library-global application
  configuration.
- Updated the coordinated package baseline to Selecto `0.4.9`.
- Bump package version to `0.4.10`.

V 0.4.9
--------

- Added `mix selecto_components.verify` with bounded-exhaustive verification of
  action-visibility monotonicity.
- Fixed decision merging so a resolver cannot downgrade an explicitly hidden
  action to disabled and make it visible.
- Updated the core Selecto lower bound to `0.4.8` for the shared bounded model
  checker.
- Bump package version to `0.4.9`.

V 0.4.8
--------

- Relaxed Selecto ecosystem dependency guidance to allow the coordinated 0.5
  release line while preserving the current 0.4 lower bounds.
- Updated packaged `selecto` compatibility to require `>= 0.4.6`.
- Bump package version to `0.4.8`.

V 0.4.7
--------

- Fixed ListPicker update handling across field-picker contexts so selected and
  available item state stays synchronized when keyboard and picker operations
  move, add, remove, or reorder fields.
- Updated packaged `selecto` compatibility to require `>= 0.4.5`.
- Bump package version to `0.4.7`.

V 0.4.6
--------

- Added CTE-backed fields directly to the normal view-column pickers with a
  dedicated `CTE` badge, so users can discover and select overlay CTE columns
  without a separate CTE-management control.
- Automatically derive, persist, and re-apply required CTEs when CTE-backed
  fields are selected, reordered, submitted, or restored from saved views, so
  CTE-backed project views load and round-trip cleanly.
- Added adjacent `Group By` linking controls so aggregate builders can chain
  neighboring dimensions into a composite rollup/grouping block without manual
  query editing.
- Updated aggregate rollup processing to collapse linked `Group By` fields into
  composite grouping elements, so linked dimensions execute as one grouped
  block instead of independent rollup steps.
- Updated aggregate table rendering so linked group blocks display as a single
  header/value pair such as `State / Title / Rank`, and clicking the combined
  row applies the full linked drill-down filter set.
- Fixed UUID-aware filter and aggregate flows so filter widgets, aggregate
  processors, and related schema helpers correctly preserve and coerce UUID
  values across apply/restore paths.
- Fixed exports with duplicate column headers so dataset/export output remains
  stable when selected fields or aliases collide.
- Fixed aggregate drill-down filter promotion so promoted filters and related
  aggregate interactions preserve the expected filter state.
- Added a scoped keyboard shortcut foundation for the Selecto form, including
  shortcut config, a help modal, view switching, export-tab navigation, and
  `Cmd/Ctrl + Enter` apply handling.
- Expanded the default shortcut set with filter focus, previous/next tab
  navigation, and direct CSV/TSV/JSON/XLSX export shortcuts.
- Added keyboard-driven filter insertion from the filter search: arrow keys
  highlight visible filter columns, Enter adds the highlighted filter, and
  Escape clears the search.
- Fixed keyboard shortcut help so it stays hidden until requested and tightened
  filter-picker key handling so Arrow/Enter/Escape remain scoped to the picker.
- Updated filter search Enter handling so it adds a filter directly when the
  visible match is unambiguous, without guessing from a longer result list.
- Added keyboard controls for applied filter rows: ArrowUp/ArrowDown move
  between filters, Enter focuses the value editor, Delete/Backspace removes,
  and Escape returns to filter search.
- Added keyboard picker behavior to ListPicker available-field searches:
  ArrowUp/ArrowDown move through visible fields, Enter adds the highlighted or
  only matching field, and Escape returns to or clears the search.
- Added keyboard controls for selected ListPicker fields: ArrowUp/ArrowDown
  move focus, Alt+ArrowUp/Alt+ArrowDown reorder, Delete/Backspace remove, and
  Enter toggles the selected field editor.
- Added results-table keyboard navigation: `R` focuses results, arrow keys move
  through result cells, Enter opens row/drill-down actions, PageUp/PageDown
  paginate, and Escape returns to the View Controller.
- Added `F then G` and `F then A` shortcuts to open the controller and jump
  directly to the Aggregate view's Group By and Aggregate field pickers.
- Added `F then S`, `F then O`, `F then X`, `F then Y`, and `F then R`
  shortcuts for Detail selected fields, Detail ordering, and Graph axis/series
  field pickers.
- Fixed custom datetime bucket SQL so relative date buckets such as
  `today, yesterday, 2-7, 8+` compile into valid date comparisons instead of
  invalid timestamp-vs-integer SQL.
- Bump package version to `0.4.6`.

V 0.4.5
----------

- Refactored `SelectoComponents.Form` into focused composed sections including
  `Header`, `Tabs`, `ViewPanel`, `FilterPanel`, `SavePanel`, `ExportPanel`,
  `ModalRouter`, `TabPanel`, `SubmitFooter`, and `PromotedFilterEditor`, so the
  root form module is mostly orchestration.
- Added focused render/component regression coverage for the extracted form
  surfaces instead of relying only on the monolithic form tests.
- Fixed `ParamsState.view_filter_process/2` so `IN`/`NOT IN` filters preserve
  duplicate submitted `selected_ids` values while still deduping newly committed
  pasted values.
- Continued runtime theming across form managers and major view/config surfaces,
  including aggregate, detail, graph, map, saved-view, exported-view, scheduled
  export, and filter-set helpers.
- Replaced release-unsafe runtime `Mix.env/0` calls with a release-safe
  environment helper across view/error/debug surfaces.
- Sanitized invalid non-UTF8 binary values before rendering aggregate/detail/
  graph/map display paths so LiveView JSON encoding does not crash on bad source
  bytes.
- Fixed DaisyUI/themed checkbox rendering across aggregate grid/config forms and
  filter-controller toggles so checked state remains visible.
- Updated packaged `selecto` compatibility to require `>= 0.4.3`.
- Bump package version to `0.4.5`.

V 0.4.4
--------

- Added filter persistence for `ListPicker` and `TreeBuilder` so selected filter
  state survives the relevant component workflows.
- Added aggregate `True Count` / `False Count` options and a `Treat NULL as 0`
  sum toggle, including aggregate summary and processing coverage for the new
  behaviors.
- Updated packaged `selecto` compatibility to require `>= 0.4.2`.

V 0.4.3
--------

- Fixed denormalized detail subselect generation for nested joins that revisit
  the same target schema, so paths like workspace team members vs. employee
  managers no longer collapse into the same `json_agg(...)` subquery.
- Preserved explicit join ancestry in denormalization detection and subselect
  config generation, and added regression coverage for repeated-schema nested
  joins.
- Updated packaged `selecto` compatibility to require `>= 0.4.1` for the
  nested-subselect correlation fix.

V 0.4.2
--------

- Updated aggregate Grid view to bypass pagination so the full 2D result renders
  at once instead of splitting across pages.
- Added a Grid color-scale legend plus sticky top/left headers inside a scrollable
  viewport so wide and tall colorized grids stay readable.
- Updated aggregate Grid exports so CSV and JSON downloads preserve the rendered
  grid shape instead of falling back to flat aggregate rows.
- Reworked SelectoComponents error handling so query, configuration, persistence,
  export, filter-set, and drill-down failures report clearer stage-aware messages
  with next-step guidance.
- Added regression coverage for unpaginated grid rendering, legend display, and
  sticky grid layout behavior, plus grid-shaped export output and stage-aware
  error rendering.

V 0.4.1
--------

- Fixed the detail-form denormalization toggle so submit preserves unchecked
  state instead of re-enabling the checkbox on apply.
- Fixed denormalization detection for joins targeting composite primary keys by
  normalizing join-key comparisons before deciding whether a join fans out.
- Added regression coverage for composite-key denormalization detection.

V 0.4.0
--------

- Updated SelectoComponents compatibility for the external adapter architecture
  introduced in `selecto 0.4.0`.
- Renamed component auto-pivot and routing terminology to `retarget`, and
  updated local workspace dependency detection so sibling Selecto packages are
  used automatically during ecosystem development.
- Fixed PostgreSQL adapter detection so repo-backed execution paths treat
  `SelectoDBPostgreSQL.Adapter` as the PostgreSQL path instead of the generic
  adapter path.
- Fixed aggregate rollup view generation to avoid empty `1..0` range warnings
  when no group-by fields are selected.
- Fixed submit-path state updates to call `ParamsState.params_to_state/2` with
  the correct argument order during `view-apply` handling.
- Fixed validate/apply flows so updating one view preserves sibling detail,
  aggregate, and graph configurations instead of clobbering them.
- Fixed saved views to persist and restore the full multi-view configuration,
  including filters and non-active view state.
- Fixed aggregate form rendering after saved-view restore when view configs are
  loaded with string keys.
- Fixed detail-cell rendering safety for tuple-backed values (for example raw
  datetime tuples) so detail views render inspected tuple text instead of
  raising `Phoenix.HTML.Safe` protocol errors.
- Added regression coverage for tuple-backed detail values, multi-view
  save/restore behavior, submit-path state ordering, and aggregate restore
  rendering.
- Added MSSQL aggregate pagination regression coverage for count-query aliasing
  (`selecto_aggregate_count(...)`) to keep SQL Server aggregate pagination
  generation stable.

V 0.3.21
--------

- Added configurable detail row actions with support for overlay-defined
  `iframe_modal` and `live_component` behaviors.
- Fixed row-click action state handling and stabilized popup/detail interactions
  across LiveView updates.
- Improved item picker configuration and editor stability for compact selected
  item workflows.
- Raised the minimum supported Elixir version to `1.18`.
- Bump package version to `0.3.21`.

V 0.3.20
--------

- Redesigned the item picker selected-list UI to use compact one-line summaries,
  inline edit panels, outside-click close behavior, and drag/drop reordering
  while keeping available items on the left and selected items on the right.
- Fixed item-picker drag/drop reordering so drops work consistently in both
  directions and selected-row editor state remains stable across LiveView
  updates while editing.
- Updated Detail, Aggregate, and Graph picker summaries to show
  `alias / field-name` when an alias is present, followed by lighter-weight
  format/status text for faster scanning.
- Changed Graph view queries to use plain grouped dimensions instead of SQL
  `ROLLUP`, preventing subtotal/grand-total rows from appearing as chart data.
- Moved active SelectoComponents runtime hooks to Phoenix LiveView colocated
  hooks, including picker, modal, theme, table, and dashboard interactions, so
  host apps no longer need copied SelectoComponents hook bundles.
- Updated compact picker summaries to show human-readable datetime format labels
  like `day of week` instead of raw format tokens such as `D`.
- Bump package version to `0.3.20`.

V 0.3.19
--------

- Fixed URL serialization to compact raw submitted form params before push-patch,
  so filters and view-item sections use short outer keys (`k0`, `k1`, ...)
  instead of UUID keys in the browser URL.
- Preserved UUID identity inside each serialized payload while shortening URL
  query strings for filters, group-by, aggregate, selected, and graph params.
- Added regression coverage for compacting raw UUID-keyed form params.
- Bump package version to `0.3.19`.

V 0.3.18
--------

- Added optional Aggregate Grid mode (toggle in aggregate form) that renders a
  2D table when exactly 2 group-by fields and 1 aggregate are configured.
- Wired aggregate grid state through params/view meta so the setting persists
  across form updates and URL/view-config round-trips.
- Added aggregate date/filter alignment for grouped datetime formats
  (`YYYY-WW`, `D`, `MM`, `DD`, `HH24`) plus weekday shortcuts
  (`weekdays`, `weekends`, `monday`...`sunday`).
- Unified datetime formatting options across Aggregate, Detail, and Graph
  configuration UIs (including week/quarter/day-of-week and bucket formats),
  and aligned Graph/Detail processing to support the same format set.
- Fixed datetime filter comparator switching so filter rows remount when the
  input shape changes and grouped datetime controls render consistently.
- Fixed quick-select filter persistence through validate/apply flow so selected
  shortcuts like `This Week` survive submit and continue to apply correctly.
- Fixed aggregate grid drill-down to disambiguate repeated datetime fields by
  group index, sort numeric headers like hour-of-day correctly, and allow cell
  click-through filtering on both dimensions.
- Shortened serialized URL params for filters and view item lists by using
  compact outer keys while preserving UUID identity inside each payload.
- Added regression tests for aggregate grid rendering/validation and grouped
  date-drilldown filter mapping.
- Bump package version to `0.3.18`.

V 0.3.17
--------

- Fixed aggregate drill-down date filtering so datetime-backed fields (including
  year and quarter groupings) produce valid date-range filters without
  `NaiveDateTime`/`DateTime` encode mismatches.
- Added quarter (`YYYY-Q`) drill-down parsing and regression coverage for year
  and quarter date-group filter generation.
- Fixed aggregate view NULL-group rendering so data buckets display as
  clickable `[NULL]` values and drill down to `IS_EMPTY` filters instead of
  being treated as grand totals.
- Reduced URL bloat by using compact per-row param keys in detail form
  serialization while preserving stable UUID identity in the payload.
- Bump package version to `0.3.17`.

V 0.3.16
--------

- Fixed detail-header sorting to emit Selecto-compatible `order_by` terms for
  descending sorts (`{:desc, field}`) instead of appending `" DESC"` to field
  names.
- Added regression coverage for enhanced-table sorting expression generation.
- Bump package version to `0.3.16`.

V 0.3.15
--------

- Kept detail-mode rows positional through params-state normalization and detail
  rendering to prevent value loss when duplicate DB column names are returned.
- Updated detail modal row mapping to build collision-safe record maps with
  deterministic deduped keys (`field`, `field_2`, `field_3`, ...).
- Added regression coverage for duplicate-key modal mapping behavior.
- Bump package version to `0.3.15`.

V 0.3.14
--------

- Fixed detail-mode row mapping to preserve Selecto alias semantics when
  database-returned column names collide (for example, selecting multiple
  `co_name` fields from different joins).
- Fixed denormalization nested-table column ordering so subselect fields render
  in view-config selection order instead of map-key/alphabetical order.
- Added regression tests for detail alias-collision mapping and nested subselect
  key ordering.
- Bump package version to `0.3.14`.

V 0.3.13
--------

- Updated package metadata description to better communicate the LiveView query
  builder and data exploration focus.
- Added package links for SQL pattern references and the hosted demo
  (`https://seeken.github.io/selecto-sql-patterns`,
  `https://testselecto.fly.dev`).
- Bump package version to `0.3.13`.

V 0.3.12
--------

- Removed remaining legacy bracket field parsing helpers in table/detail helper
  paths so joined-field parsing consistently uses current syntax handling.
- Removed legacy view runtime/UI compatibility paths to keep view wiring
  aligned with the current runtime surface.
- Hardened drill-down routing by requiring indexed drill-down filter params and
  updating aggregate drill-down parameter handling accordingly.
- Added/expanded drill-down and SQL-injection test coverage for stricter param
  handling.
- Fixed debug-panel SQL highlighting by using the registered `makeup_sql`
  lexer and token-compatible style classes.
- Updated Selecto dependency expectation to `>= 0.3.10 and < 0.4.0`.
- Bump package version to `0.3.12`.

V 0.3.11
--------

- Added an OTP application runtime (`SelectoComponents.Application`) that boots
  a supervised task supervisor and metrics collector.
- Moved performance metrics storage from process state into bounded ETS tables
  with periodic retention cleanup and explicit query/error caps.
- Switched cache hit/miss tracking to `:counters` for better throughput under
  sustained UI query activity.
- Added/expanded tests for runtime supervision, metrics retention behavior,
  cache counter accuracy, timeline output, and cleanup paths.
- Bump package version to `0.3.11`.

V 0.3.10
--------

- Added configurable multi-layer map styling controls for map views.
- Added geometry-aware layer controls and generated map legends.
- Added map scale controls and generated scale legend rendering.
- Added categorical map mappings and breadcrumb track overlays.
- Added track start/end markers and optional direction arrows.
- Added optional breadcrumb arrow endpoint controls.
- Added map clustering support and saved-map roundtrip persistence handling.
- Hardened map rendering and set-shape compatibility handling.
- Hardened shared filter decoding paths and redacted filter-set debug logs.
- Added StreamData property roundtrip tests for shared filter decoding and
  params/filter-state processing.
- Bump package version to `0.3.10`.

V 0.3.9
-------

- Added server-side aggregate pagination flow that executes page-scoped queries
  (`LIMIT/OFFSET`) and aggregate total-row counting, instead of always loading
  full aggregate result sets into memory before paging.
- Updated aggregate page controls to request page changes through parent view
  query execution, including `aggregate_page` URL-state synchronization.
- Added aggregate rendering metadata and UI handling for server-paged results.
- Added aggregate pagination cache reuse for page-count metadata and previously
  fetched pages to reduce repeated query cost while navigating between pages.
- Stabilized server-side aggregate pager interactions by preventing optimistic
  page-number jumps and disabling controls while a page fetch is in flight.
- Added aggregate page-boundary context rows so parent group headers are shown
  at the top of continued pages with a `(continued)` marker.
- Updated submit/saved-view reload flows to clear detail and aggregate page
  caches before re-execution, ensuring explicit reloads use fresh query data.
- Added configurable aggregate client-row cap (`:aggregate_max_client_rows`,
  default `10_000`) to protect render responsiveness when aggregate mode uses
  `per_page = all`.
- Bump package version to `0.3.9`.

V 0.3.8
-------

- Added `usage-rules.md` with concise package guidance for agentic tooling and
  dependency rule aggregation workflows.
- Added `MULTI_TENANT_USAGE_PATTERNS.md` with package-specific guidance for
  tenant-scoped LiveView state, saved views, filter sets, and view wiring.
- Added `SelectoComponents.Tenant.scoped_context/3` for generating stable
  tenant-scoped context keys used by persistence adapters.
- Updated `SelectoComponents.Form` to tenant-scope saved view context and
  filter-set domain values when `tenant_context` is present in assigns.
- Added tenant helper tests for context pass-through and tenant-scoped key
  formatting.
- Expanded tenant helper tests to verify cross-tenant saved-view/filter-set key
  isolation and atom-context key normalization.
- Fixed detail-view row rendering when selected-column configs arrive in mixed
  legacy shapes (map/list/tuple) by normalizing selected entries and preserving
  UUID/field metadata.
- Added resilient detail-cell value lookup fallback (uuid -> field/alias ->
  positional index) to prevent blank rows when query result maps use atom/string
  key variants.
- Added detail-view `count_mode` options (`exact`, `bounded`, `none`) with
  normalization and form wiring for count strategy control.
- Optimized detail pagination with lightweight count projections, optional
  count-skipping mode, and keyset pagination fallback for deep sequential pages.
- Added detail query telemetry (`[:selecto_components, :detail, :query]`) with
  count timing, page fetch timing, and cache hit/miss measurements.
- Bump package version to `0.3.8`.

V 0.3.7
-------

- Added optional saved-view management callbacks to the
  `SelectoComponents.SavedViews` behavior (`list_views/1`, `rename_view/3`,
  `delete_view/2`) so host apps can provide richer saved-view UIs.
- Updated save-view lifecycle handling to emit a `{:saved_view_saved, name}`
  message after successful save, enabling parent LiveViews to refresh saved
  view lists immediately.
- Bump package version to `0.3.7`.

V 0.3.6
-------

- Added string aggregate/group-by bucketing format `text_prefix` with configurable
  prefix length (default 2) and optional leading-article removal (`a`, `an`,
  `the`) for grouping labels.
- Added aggregate drill-down handling for text-prefix buckets, including proper
  `Other` bucket behavior and filter metadata propagation.
- Added a new standard text filter operator, `Begins With` (`STARTS`), with an
  optional UI toggle to ignore leading articles during matching.
- Updated filter execution to support article-aware starts-with matching via
  normalized SQL expressions while preserving existing parameterized behavior.
- Added a case-insensitive mode for text filters, including starts-with and
  article-aware matching paths.
- Limited "ignore leading articles" controls to `=` and `STARTS`, and made
  text-prefix drill-down filters auto-enable case-insensitive matching when
  article stripping is active.
- Added test coverage for text-prefix SQL generation, aggregate processing,
  drill-down conversion, and begins-with filter execution paths.
- Bump package version to `0.3.6`.

V 0.3.5
-------

- Added extension-aware view registration through
  `SelectoComponents.Extensions.merge_views/2`, wired into form initial state
  setup so extension-provided views are available without manual view list edits.
- Added a built-in map view system (`Views.Map`) with form/process/component
  modules, including Leaflet + OpenStreetMap rendering via colocated hooks.
- Added map-view processing support for spatial projections
  (`ST_AsGeoJSON` selector generation), popup/color field options, and
  extension/domain map defaults.
- Decoupled map spatial type checks from direct PostGIS module calls by using
  `Selecto.TypeSystem` spatial category detection.
- Added extension/map test coverage for view merge behavior and map
  process/component rendering helpers.
- Added `map` as a valid saved-view label/type surface in supporting modules.
- Bump package version to `0.3.5`.
- Update Selecto dependency expectation to `>= 0.3.3 and < 0.4.0`.

V 0.3.4
-------

- Refactored detail-view query pagination/count/cache behavior into
  `SelectoComponents.Views.Detail.QueryPagination` to reduce view-specific
  logic in form state plumbing.
- Added view-scoped options helpers (`Views.Detail.Options`,
  `Views.Aggregate.Options`) and routed detail/aggregate option normalization
  through those modules.
- Simplified `SelectoComponents.Form.ParamsState` by delegating view-specific
  mode checks and option handling to the corresponding view modules.
- Delegated remaining view-specific form event behavior to view modules:
  detail page updates now route through `Views.Detail.Pagination`, and
  aggregate drill-down filter application routes through
  `Views.Aggregate.DrillDown`.
- Moved graph chart drill-down filter application/mode switching into
  `Views.Graph.DrillDown`, leaving form event handlers as dispatch/orchestration
  wrappers.
- Fixed aggregate-to-detail drill-down transitions by normalizing drill-down
  target view mode handling and hardening drill-down param building when
  `used_params` is missing.
- Fixed delegated view handlers to call `ParamsState.view_from_params/2` with
  correct argument ordering (restores aggregate drill-down transitions and
  detail/graph delegated view updates).
- Refreshed formal view-interface docs to clarify that 0.3.4 helper-module
  compartmentalization is additive and does not change
  `SelectoComponents.Views.System` callbacks.
- Implemented export-tab downloads for JSON/CSV from current query results,
  including browser download hook wiring and export payload formatting helpers.
- Bump package version to `0.3.4`.

V 0.3.3
-------

- Added numeric bucket increment shorthand support (`*/N`, e.g. `*/10`) for
  aggregate/group-by bucket formatting, producing fixed-width ranges such as
  `0-9`, `10-19`, etc.
- Updated detail view pagination to execute with `LIMIT/OFFSET`, run a total
  count query, cache the first three pages, and prefetch later pages in
  multi-page chunks while navigating.
- Fixed detail pagination count-query generation to preserve an explicit empty
  `order_by` list, preventing `KeyError` crashes in Selecto SQL builder.
- Improved error reporting for view execution failures with development-time
  debug details shown in the main results error panel.
- Added detail-page cache memory metrics to the debug panel (bytes, cached
  pages, cached rows).
- Fixed debug SQL display to persist the most recent executed query when detail
  pagination serves results from cache.
- Refreshed detail pagination UI with first/last buttons, clearer range text
  (`X-Y of N rows`), improved navigation icons, and strict boundary clamping.
- Added aggregate-result pagination with default 100 rows/page, selectable page
  sizes (`30`, `100`, `200`, `300`, `all`) from aggregate view configuration,
  first/last navigation controls, and hard boundary clamping.
- Aggregate views now keep full result sets in memory for paging and expose
  cache memory usage in the debug panel.
- Fixed aggregate next/prev paging interactions so page changes apply correctly
  from component events even when max-page metadata is computed at render time.
- Added detail view `max_rows` control (default `1000`, options: `100`,
  `1000`, `10000`, `all`) and enforced max-row limits in detail query/count
  pagination flow.
- Bump package version to `0.3.3`.

V 0.3.2
-------

- Added debug-panel access hardening with explicit request flags and secure
  token validation in production mode.
- Added support for rendering a custom detail modal component via
  `detail_modal_component`.
- Improved aggregate processing for group-by selectors by limiting COALESCE
  wrapping to text-compatible fields, preventing SQL type mismatches.
- Improved filter rendering/processing with broader operator handling and
  better enum-oriented behavior in form pipelines.
- Added aggregate drill-down test coverage for bucketed group-by behavior.
- Bump package version to `0.3.2`.
- Update Selecto dependency expectation to `>= 0.3.2 and < 0.4.0`.
- Keep documented/core flows and strict test compilation passing.
- Cleanup release artifacts and non-package roadmap files.

V 0.3.1
-------

- Bump package version to `0.3.1`.
- Update Selecto dependency expectation to `>= 0.3.1 and < 0.4.0`.
- Prune unwired experimental modules to reduce alpha surface area.
- Keep documented/core flows and strict test compilation passing.
- Many improvements and fixes

V 0.2.8
-------

- Fixes for saved views

V 0.2.6
-------

- Saved View Module support
- Filter form features & fixes TODO

V 0.2.5
-------

- refactor view selection system / modularize views
- cleanup agg & detail view forms/proc/comp
- add date filters to form from agg

V 0.2.4
-------

- use heroicons
- bug fix
- only add filters to state on validate

V 0.2.3
-------

- Fix bugs in filters and active tab

V 0.2.2
-------

- add filters to tree builder and list pickers
- results & form components
- cleanup & refactor view_selector
- Update look and feel of view selector form
  
V 0.2.1
-------

- Update URL on view
- group by updates
- support defaults

V 0.2.0
-------

- Support custom filters
- aggregate views/filters

V 0.1.3
-------

- move handle_params into view selector
- support for components columns
- support for enum filters

V 0.1.2
-------

- Support for link columns
- Use columns selected rather than aliases to build view
- bug fixes

V 0.1.1
-------

- Add simple pagination on detail views
- fix filter persistance in liveview

V 0.1.0
-------

- Initial Release
