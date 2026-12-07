# API reference: Logistics Route Optimization Agent

For operators and integrators. Every route, collection, setting and error the extension exposes. The extension has no schedules, no functions an operator calls directly and no events it writes, so those headings are absent.

## Contents

1. [Routes](#1-routes)
2. [Tables](#2-tables)
3. [Settings](#3-settings)
4. [Errors](#4-errors)

All routes are served by one sandbox function, `bff`, under `<gateway-url>/@<project-slug>/extensions/logistics-route-optimization-agent/api`. Every route takes an operator token as `Authorization: Bearer <token>`. The gateway checks the token and the role before the agent runs. A wrong token or role is answered by the gateway and is not listed in the error table.

An error body is always `{ "ok": false, "error": "<text>", "code": "<code>" }`; `COLLECTION_MISSING` adds `"collection": "<name>"`. Branch on `code`. The `error` text is for people.

A failure also carries `message` (the same text as `error`) and `context` (the other fields of the failure).

## 1. Routes

### `POST /batches/optimize`

Optimizes 1 to 25 route plans (the install setting `max_plans_per_batch` can lower the cap), at most 5 at a time, and queues each result as a proposal under one `batch_id`.

| | |
|---|---|
| Called by | operator |
| Needs | role `PROJECT_EDITOR` or higher, in the project of the URL |
| Idempotent | no: each call creates a new `batch_id` and new proposals |
| Limits | 25 plans; 100 stops per plan; 5 model calls at once; 25 s budget for the call |

**Input**

| Field | Type | Required | Default | Notes |
|---|---|---|---|---|
| `plans` | array of plan | yes | | 1 to 25 entries; fewer when the install setting `max_plans_per_batch` is lower. |
| `plans[].plan_id` | string | yes | | 1 to 128 characters. |
| `plans[].source` | string | yes | | 1 to 64 characters. Where the plan came from, such as `onfleet`. |
| `plans[].depot` | object | yes | | `lat` (number, -90 to 90), `lng` (number, -180 to 180), `label` (string, up to 200 characters, may be empty). |
| `plans[].stops` | array of stop | yes | | 1 to 100 stops. |
| `plans[].vehicle` | object | yes | | `vehicle_id` (string, 1 to 128 characters), `capacity_kg` (number, greater than 0), `max_leg_minutes` (number, greater than 0), `hazmat_class` (string of 1 to 64 characters, or `null`). |
| `plans[].horizon_start`, `plans[].horizon_end` | ISO 8601 timestamp | yes | | The planning horizon. |

A stop:

| Field | Type | Required | Default | Notes |
|---|---|---|---|---|
| `stop_id` | string | yes | | 1 to 128 characters; unique within the plan. |
| `label` | string | yes | | Up to 200 characters, may be empty. |
| `lat`, `lng` | number | yes | | -90 to 90 and -180 to 180. |
| `weight_kg` | number | yes | | 0 or more. |
| `window_start`, `window_end` | ISO 8601 timestamp | yes | | The delivery window. |
| `shipment_ids` | array of string | yes | | Up to 100 entries of 1 to 128 characters. |
| `service_minutes` | number | yes | | 0 or more. Time spent at the stop. |

**Output** (status 200, even when a plan fails)

| Field | Type | Notes |
|---|---|---|
| `batch_id` | string | Shared by every route of this call. Use it to read the routes back. |
| `plan_count` | integer | Plans received. |
| `succeeded`, `failed`, `not_started` | integer | The three add up to `plan_count`. |
| `results` | array of object | One per plan, in request order. |
| `results[].plan_id` | string | |
| `results[].ok` | boolean | |
| `results[].status` | string | `queued` on success; `failed` or `not_started` otherwise. |
| `results[].route_id` | string | Present on success. |
| `results[].route_order` | array of string | Present on success. Stop ids in visiting order. A known stop can be missing; none repeats. |
| `results[].leg_minutes` | array of number | Present on success. As many entries as `route_order`, or one more. |
| `results[].total_minutes` | number | Present on success. Within 1.5 of the sum of `leg_minutes`. |
| `results[].total_distance_km` | number | Present on success. Great-circle km, depot to each stop in order, no return leg, 2 decimals. |
| `results[].consolidation_suggestions` | array of object | Present on success. Up to 10 of `{ shipment_ids: array of string, reason: string }`. |
| `results[].constraint_violations` | array of string | Present on success. The model's warnings; may be empty. |
| `results[].confidence` | number | Present on success. 0 to 1. |
| `results[].code` | string | Present when `status` is `failed`: the code that plan would have returned alone. |
| `audit` | string | `failed` when the install switch `audit_inference_execution_enabled` is on and an audit emit was refused; the route plans are unaffected. Absent otherwise. |

A failed plan does not stop the others. A plan the budget did not reach comes back as `not_started`; send it again.

**Errors**

| Code | Status | When | What to do |
|---|---|---|---|
| `K9O_VALIDATION_ERROR` | 400 | `plans` is missing, empty or not an array, or a plan or stop is invalid (the text names `plans[i]` and the field, not the value). | Fix the request. |
| `COLLECTION_MISSING` | 409 | The `route_plans` collection does not exist in the project. The body also carries `collection`. In a batch it fails the whole request. | Yes, once an operator creates the collection |
| `LOGISTICS_ROUTE_OPTIMIZATION_AGENT_BATCH_TOO_LARGE` | 413 | More plans than the cap: 25, or the lower `max_plans_per_batch` setting. | Split the batch. |
| `LOGISTICS_ROUTE_OPTIMIZATION_AGENT_SETTINGS_UNAVAILABLE` | 503 | The install settings could not be read, or one is outside its bounds. Nothing was sent to the model. | Yes, once the setting is readable and valid |
| `LOGISTICS_ROUTE_OPTIMIZATION_AGENT_SETTING_REFUSES_OPTIMIZATION` | 409 | The default model is not on the allowed models. Nothing was sent to the model. | Yes, once the settings agree |

Per-plan failures appear in `results[].code`: `..._MODEL_OUTPUT_INVALID`, `..._CAPACITY_INVARIANT_VIOLATED`, `..._INFERENCE_FAILED`, `..._WRITE_FAILED`. A plan is attempted once.

**Example**: `snippets/illustrative/optimize-routes.sh`, `snippets/illustrative/optimize-routes.sh`

### `GET /batches/:batch_id/status`

Summarizes one batch's approved routes.

| | |
|---|---|
| Called by | operator |
| Needs | role `PROJECT_VIEWER` or higher |
| Idempotent | yes (a read) |
| Limits | `batch_id` is 1 to 128 characters; counts at most 500 approved routes |

**Input**

| Field | Type | Required | Default | Notes |
|---|---|---|---|---|
| `batch_id` | string (path) | yes | | The id from `optimize`. |

**Output** (status 200)

| Field | Type | Notes |
|---|---|---|
| `batch_id` | string | |
| `approved_route_count` | integer | Approved routes that no approved reroute has replaced. Proposals that wait, and plans that failed, are not counted. |
| `stop_count` | integer | Stops across those routes' `route_order`. |
| `total_duration_min` | number | Sum of `total_minutes`. |
| `total_distance_km` | number | Sum of the routes' distances. Absent when no route stored one. |
| `latest_approved_route_at` | ISO 8601 timestamp | The newest `route_at` among them. |

**Errors**

| Code | Status | When | What to do |
|---|---|---|---|
| `K9O_VALIDATION_ERROR` | 400 | `batch_id` is empty or longer than 128 characters. | Fix the id. |
| `LOGISTICS_ROUTE_OPTIMIZATION_AGENT_BATCH_NOT_FOUND` | 404 | No approved route has this batch id: they wait for approval, were rejected, or were erased. | Approve the proposals, then read again. |
| `LOGISTICS_ROUTE_OPTIMIZATION_AGENT_READ_FAILED` | 502 | The read failed. | Send again. |

**Example**: `snippets/illustrative/read-routes.sh`, `snippets/illustrative/read-routes.sh`

### `GET /routes`

Lists one batch's approved routes, oldest first by `route_at`.

| | |
|---|---|
| Called by | operator |
| Needs | role `PROJECT_VIEWER` or higher |
| Idempotent | yes (a read) |
| Limits | 50 routes by default, 500 at most; no cursor |

**Input** (query string)

| Field | Type | Required | Default | Notes |
|---|---|---|---|---|
| `batch_id` | string | yes | | 1 to 128 characters. |
| `limit` | integer | no | 50 | 1 to 500. |

**Output** (status 200)

| Field | Type | Notes |
|---|---|---|
| `items` | array of route | Empty when nothing is approved. A route that an approved reroute replaced is left out. |
| `items[].route_id`, `batch_id`, `plan_id`, `source`, `vehicle_id` | string | |
| `items[].route_order` | array of string | |
| `items[].leg_minutes` | array of number | |
| `items[].total_minutes` | number | |
| `items[].consolidation_suggestions` | array of object | `{ shipment_ids, reason }`. |
| `items[].constraint_violations` | array of string | |
| `items[].confidence` | number | 0 to 1. |
| `items[].route_at` | ISO 8601 timestamp | When the route was generated, not when it was approved. |
| `items[].total_distance_km` | number | Absent on a record stored without one. |
| `items[].supersedes` | string | The route this one replaced. Present on a rerouted route. |
| `items[].reroute_reason` | string | Present on a rerouted route. |

The stored plan (depot, stops, vehicle) is not returned.

**Errors**

| Code | Status | When | What to do |
|---|---|---|---|
| `K9O_VALIDATION_ERROR` | 400 | `batch_id` is missing or out of bounds, or `limit` is not an integer from 1 to 500. | Fix the parameter. |
| `LOGISTICS_ROUTE_OPTIMIZATION_AGENT_READ_FAILED` | 502 | The read failed. | Send again. |

**Example**: `snippets/illustrative/read-routes.sh`, `snippets/illustrative/read-routes.sh`

### `POST /routes/reroute`

Re-solves one approved route after a disruption and queues the result as a new route that supersedes the old one.

| | |
|---|---|
| Called by | operator |
| Needs | role `PROJECT_EDITOR` or higher |
| Idempotent | no: each call queues a new proposal |
| Limits | one route per call |

**Input**

| Field | Type | Required | Default | Notes |
|---|---|---|---|---|
| `route_id` | string | yes | | 1 to 128 characters. An approved route. |
| `reason` | string | yes | | `traffic`, `vehicle_breakdown`, `customer_cancel`, `weather` or `capacity_change`. |
| `affected_stop_id` | string | for `customer_cancel` | none | 1 to 128 characters; a stop of the route. `customer_cancel` removes it. For other reasons it is passed to the model as a note. |
| `vehicle` | object | for `vehicle_breakdown` and `capacity_change` | the route's vehicle | Same fields as `vehicle` in `optimize`. For `vehicle_breakdown` it must have a different `vehicle_id`. For `capacity_change` it is the new vehicle. For the other reasons it replaces the vehicle when sent. |

The route's stored plan supplies the depot, the stops and the horizon. Every stop of the plan is re-sequenced; the agent does not know which have been served.

**Output** (status 200)

| Field | Type | Notes |
|---|---|---|
| `route_id` | string | The new route's id. |
| `supersedes` | string | The old route's id. |
| `batch_id`, `plan_id` | string | Those of the old route. |
| `audit` | string | `failed` when the install switch `audit_inference_execution_enabled` is on and an audit emit was refused; the route plan is unaffected. Absent otherwise. |
| `vehicle_id` | string | The vehicle the new route is for. |
| `status` | string | `queued`. |
| `reason` | string | Echo of the input. |
| `route_order`, `leg_minutes`, `total_minutes`, `total_distance_km`, `consolidation_suggestions`, `constraint_violations`, `confidence` | | As in the optimize results. |

Whether a route was already replaced is decided from approved records only. Two reroutes of one route sent before either is approved are both accepted; when both are approved, both are listed.

**Errors**

| Code | Status | When | What to do |
|---|---|---|---|
| `K9O_VALIDATION_ERROR` | 400 | A field is missing or out of bounds; `reason` is not one of the five; `customer_cancel` without `affected_stop_id`; `capacity_change` without `vehicle`; `affected_stop_id` is not a stop of the route; cancelling would leave no stop. | Fix the request. |
| `LOGISTICS_ROUTE_OPTIMIZATION_AGENT_ROUTE_NOT_FOUND` | 404 | No approved route has this id. | Approve the proposal first. |
| `LOGISTICS_ROUTE_OPTIMIZATION_AGENT_ROUTE_NOT_REROUTABLE` | 409 | An approved reroute already replaced this route, or the record holds no stored plan. | Reroute the newer route. |
| `LOGISTICS_ROUTE_OPTIMIZATION_AGENT_NO_FEASIBLE_VEHICLE` | 422 | `vehicle_breakdown` without a different vehicle, or a stop weighs more than the vehicle's capacity. | Name a vehicle that can take the stops. |
| `LOGISTICS_ROUTE_OPTIMIZATION_AGENT_MODEL_OUTPUT_INVALID` | 422 | The model's answer did not pass validation. Not retried. | Send again. |
| `LOGISTICS_ROUTE_OPTIMIZATION_AGENT_CAPACITY_INVARIANT_VIOLATED` | 500 | The visited stops weigh more than the vehicle's capacity. The route is discarded. | Name a larger vehicle. |
| `LOGISTICS_ROUTE_OPTIMIZATION_AGENT_READ_FAILED` | 502 | The route could not be read. | Send again. |
| `LOGISTICS_ROUTE_OPTIMIZATION_AGENT_INFERENCE_FAILED` | 502 | The model call failed. | Send again. |
| `LOGISTICS_ROUTE_OPTIMIZATION_AGENT_WRITE_FAILED` | 502 | The proposal could not be made. | Send again. |
| `LOGISTICS_ROUTE_OPTIMIZATION_AGENT_SETTINGS_UNAVAILABLE` | 503 | The install settings could not be read, or one is outside its bounds. Nothing was sent to the model. | Yes, once the setting is readable and valid |
| `LOGISTICS_ROUTE_OPTIMIZATION_AGENT_SETTING_REFUSES_OPTIMIZATION` | 409 | The default model is not on the allowed models. Nothing was sent to the model. | Yes, once the settings agree |

**Example**: `snippets/illustrative/reroute-route.sh`, `snippets/illustrative/reroute-route.sh`

### `DELETE /plans/:plan_id/routes`

Removes every approved route of one plan, rerouted versions included. It is for answering an erasure request.

| | |
|---|---|
| Called by | operator |
| Needs | role `PROJECT_ADMIN` |
| Idempotent | yes: a repeat deletes what remains and answers `deleted: 0` when nothing does |
| Limits | 100 records read and deleted per round, up to 50 rounds (5000 records) per call |

**Input**

| Field | Type | Required | Default | Notes |
|---|---|---|---|---|
| `plan_id` | string (path) | yes | | 1 to 128 characters. |

**Output** (status 200)

| Field | Type | Notes |
|---|---|---|
| `plan_id` | string | |
| `deleted` | integer | Records removed by this call. |

It deletes directly. Proposals that wait for approval are not records and are not reached.

**Errors**

| Code | Status | When | What to do |
|---|---|---|---|
| `K9O_VALIDATION_ERROR` | 400 | `plan_id` is empty or longer than 128 characters. | Fix the id. |
| `LOGISTICS_ROUTE_OPTIMIZATION_AGENT_ERASE_QUEUED` | 409 | A project approval policy queued a delete instead of applying it. The erasure is not complete; records deleted before it stay deleted. | Approve the queued deletion or lift the policy, then call again. |
| `LOGISTICS_ROUTE_OPTIMIZATION_AGENT_ERASE_FAILED` | 502 | A read or a delete failed part way, or more than 5000 records exist. | Call again to continue. |

**Example**: `snippets/illustrative/erase-plan-routes.sh`, `snippets/illustrative/erase-plan-routes.sh`

### `POST /erasure`

The platform's subject-erasure call. Only the platform's erasure process reaches this route; an operator or any other caller gets the answer an undeclared path gets, and it takes no role.

| | |
|---|---|
| Called by | the platform's subject-erasure process |
| Needs | nothing from the caller; the platform calls it with the extension's own grant |
| Idempotent | yes: it stores nothing, so a repeat of the same `deliveryId` answers the same |
| Limits | at most 500 entries in `matches` |

**Input**

| Field | Type | Required | Notes |
|---|---|---|---|
| `deliveryId` | string | yes | 1 to 128 characters. Stable across retries. |
| `erasureId` | string | yes | 1 to 128 characters. |
| `subjectId` | string | yes | 1 to 128 characters. An opaque id; the call carries no email address or name. |
| `matches` | array | no | Per declared collection: `kind`, `name` and `count` of documents the platform matched. |

**Output** (status 200)

| Field | Type | Notes |
|---|---|---|
| `status` | string | Always `done`. |
| `outcome.deleted` | integer | Always 0: the agent holds no email address or platform user id, so it cannot match the subject to a document. |
| `outcome.not_found` | integer | The collections keyed by a plan id that it could not match: `route_plans`, so 1. |

**Errors**

| Code | Status | When | What to do |
|---|---|---|---|
| `K9O_VALIDATION_ERROR` | 400 | An id is missing or not 1 to 128 characters, or `matches` is malformed. | The platform sends a valid call; a hand-made call needs the fields above. |

Erase a plan's approved routes with `DELETE /plans/<plan-id>/routes`.

## 2. Tables

### `route_plans`

The agent's own collection. One document per approved route. The agent writes it only by proposal, reads it, and deletes from it on the erase route.

| Column | Type | Nullable | Notes |
|---|---|---|---|
| `route_id` | string | no | Returned as `route_id`. |
| `batch_id` | string | no | The batch of the optimize call; a reroute keeps the old route's batch. |
| `plan_id` | string | no | The caller's `plan_id`. The erase route matches on it. |
| `source` | string | no | |
| `vehicle_id` | string | no | |
| `route_order` | array of string | no | |
| `leg_minutes` | array of number | no | |
| `total_minutes` | number | no | |
| `consolidation_suggestions` | array of object | no | `{ shipment_ids, reason }`. |
| `constraint_violations` | array of string | no | |
| `route_confidence` | number | no | 0 to 1. |
| `route_model` | string | no | The model used: `phi-3-mini` unless the install setting `default_inference_model` says otherwise. |
| `route_at` | ISO 8601 timestamp | no | Time of generation. |
| `total_distance_km` | number | no | Great-circle km. |
| `depot` | object | no | `lat`, `lng`, `label`. |
| `stops` | array of object | no | The stops as sent, with their coordinates, weights, windows, shipment ids and service times. |
| `vehicle` | object | no | The vehicle as sent. |
| `horizon_start`, `horizon_end` | ISO 8601 timestamp | no | |
| `supersedes` | string | yes | The replaced route's id; set on a reroute. |
| `reroute_reason` | string | yes | Set on a reroute. |
| `reroute_affected_stop` | string | yes | Set on a reroute that named a stop. Not returned by the routes. |

Reads filter on `route_id`, `batch_id`, `plan_id` and `supersedes`. A read returns at most 500 records; the erase route reads 100 at a time. Records stay until the erase route removes them. The extension grants `propose`, `read` and `delete` on this collection to itself and nothing else.

## 3. Settings

Five install settings govern `POST /batches/optimize` and `POST /routes/reroute`. A project administrator sets them in the install settings; each is read on every request, and a request body cannot change one. A setting that cannot be read, or whose value is outside its bounds, refuses the request with 503 before any model call; the agent never falls back to a weaker value. The depot, stops and vehicle are request fields, not settings.

| Setting | Type | Default | Bounds | Effect |
|---|---|---|---|---|
| `optimisation_objective` | enum | `balanced` | `min-distance`, `min-time`, `balanced` | Tells the model what to favour: shortest distance, fewest minutes, or both low. The agent does not check that the proposed route is the best for the objective; it checks capacity, the stop ids and the totals the same way under each. |
| `max_plans_per_batch` | integer | 25 | 1 to 25 | The most plans one optimize call takes; more is 413. |
| `inference_models_allowlist` | list | `["phi-3-mini"]` | members of `phi-3-mini`, `mistral-7b`; at most 2 | The models that may be called. The default model must be on it, or the request is refused with 409. |
| `default_inference_model` | enum | `phi-3-mini` | `phi-3-mini`, `mistral-7b` | The one model every optimization and reroute uses. |
| `audit_inference_execution_enabled` | boolean | false | | Each model call tries to emit one audit event (model, outcome, token count, no stop data). The platform stores none yet; a refused emit never changes the result and the answer then carries `audit: "failed"`. |

## 4. Errors

The envelope carries no `reason` field: one code means one condition.

| Code | Status | Condition | A retry can succeed |
|---|---|---|---|
| `K9O_VALIDATION_ERROR` | 400 | A field, a query parameter or a path id is missing or out of bounds, or a reroute request breaks its rules. | No, until the input changes |
| `LOGISTICS_ROUTE_OPTIMIZATION_AGENT_BATCH_TOO_LARGE` | 413 | More plans than the cap: 25, or the lower `max_plans_per_batch` setting. | No, until the batch is split |
| `LOGISTICS_ROUTE_OPTIMIZATION_AGENT_SETTINGS_UNAVAILABLE` | 503 | The install settings could not be read, or one is outside its bounds. Nothing was sent to the model. | Yes, once the setting is readable and valid |
| `LOGISTICS_ROUTE_OPTIMIZATION_AGENT_SETTING_REFUSES_OPTIMIZATION` | 409 | The default model is not on the allowed models. Nothing was sent to the model. | Yes, once the settings agree |
| `LOGISTICS_ROUTE_OPTIMIZATION_AGENT_BATCH_NOT_FOUND` | 404 | No approved route has the batch id. | Yes, once a proposal is approved |
| `LOGISTICS_ROUTE_OPTIMIZATION_AGENT_ROUTE_NOT_FOUND` | 404 | No approved route has the route id. | Yes, once the proposal is approved |
| `LOGISTICS_ROUTE_OPTIMIZATION_AGENT_ROUTE_NOT_REROUTABLE` | 409 | The route was replaced by an approved reroute, or holds no stored plan. | No |
| `LOGISTICS_ROUTE_OPTIMIZATION_AGENT_ERASE_QUEUED` | 409 | A queued delete was not applied; the erasure is not complete. | Yes, after approval |
| `LOGISTICS_ROUTE_OPTIMIZATION_AGENT_NO_FEASIBLE_VEHICLE` | 422 | No named vehicle can take the stops. | No, until a vehicle is named |
| `LOGISTICS_ROUTE_OPTIMIZATION_AGENT_MODEL_OUTPUT_INVALID` | 422 | The model's answer did not pass validation: not JSON, an unknown or repeated stop, a leg count that fits neither `route_order` length nor one more, totals that differ from the legs by more than 1.5, a value out of range, or more than 10 consolidation suggestions. | Yes |
| `LOGISTICS_ROUTE_OPTIMIZATION_AGENT_CAPACITY_INVARIANT_VIOLATED` | 500 | The stops a route visits weigh more than the vehicle's capacity; the route is discarded. In a batch it appears in `results[].code` inside a 200. | Yes, with another answer or a larger vehicle |
| `LOGISTICS_ROUTE_OPTIMIZATION_AGENT_INFERENCE_FAILED` | 502 | The model call failed. | Yes |
| `LOGISTICS_ROUTE_OPTIMIZATION_AGENT_WRITE_FAILED` | 502 | The proposal could not be made. | Yes |
| `LOGISTICS_ROUTE_OPTIMIZATION_AGENT_READ_FAILED` | 502 | A read failed. | Yes |
| `LOGISTICS_ROUTE_OPTIMIZATION_AGENT_ERASE_FAILED` | 502 | An erase read or delete failed, or more than 5000 records exist. | Yes: call again |
