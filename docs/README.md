# Logistics Route Optimization Agent

Proposes the stop order for one vehicle's delivery route: the order to visit the stops in, minutes for each leg, shipments that could share a stop, and warnings about broken constraints. You send the depot, the stops and the vehicle in the request body. The agent asks the project's model service (`phi-3-mini` unless you change the model in the install settings) for the sequence, checks the answer, and queues it as a proposal that an admin approves in the platform approval queue before it is stored. It connects to no external system.

For evaluators (sections 2, 3 and 6), integrators (sections 1, 4 and 8 and the usage guide) and operators (sections 5 and 7 and the API reference).

## Contents

1. [Quick start](#1-quick-start)
2. [What it does and does not do](#2-what-it-does-and-does-not-do)
3. [Requirements](#3-requirements)
4. [Install and configure](#4-install-and-configure)
5. [Troubleshooting](#5-troubleshooting)
6. [What it stores and where it sends data](#6-what-it-stores-and-where-it-sends-data)
7. [Limits](#7-limits)
8. [Placeholders](#8-placeholders)
9. [Where to go next](#9-where-to-go-next)

## 1. Quick start

The first call is [`POST /batches/optimize`](api-reference.md#post-batchesoptimize). Have these ready:

- The extension is installed and enabled in the project, and its grants (section 3) are approved.
- You hold an operator token with the `PROJECT_EDITOR` role or higher.
- An administrator of the project is available. Each route that `optimize` queues is stored only after an admin approves it in the platform approval queue.
- The `route_plans` collection exists in the project: the extension owns it, and it holds the approved routes.
- You have filled the placeholders in section 8: `<gateway-url>`, `<project-slug>` and the operator token.

The body has `plans`, 1 to 25 entries. Each plan requires `plan_id`, `source`, `depot` (`lat`, `lng`, `label`), `stops` (1 to 100), `vehicle` (`vehicle_id`, `capacity_kg`, `max_leg_minutes`, `hazmat_class`, which may be `null`), `horizon_start` and `horizon_end`. Each stop requires `stop_id`, `label`, `lat`, `lng`, `weight_kg`, `window_start`, `window_end`, `shipment_ids` and `service_minutes`. The call answers 200 with one result per plan; a successful plan has status `queued`. After approval, `GET /batches/<batch-id>/status` returns the batch summary; before approval it answers 404 `LOGISTICS_ROUTE_OPTIMIZATION_AGENT_BATCH_NOT_FOUND`. The full path is in the [usage guide](usage-guide.md).

Set `K9O_GATEWAY_URL`, `K9O_PROJECT_SLUG` and `K9O_OPERATOR_TOKEN` ([Placeholders](#8-placeholders)), then make the first call:

Illustrative: shows the shape of the call. Replace the placeholders for your project.

```sh
#!/bin/sh
# Optimize one route plan and queue the result for approval.
# Fill in <gateway-url> and <project-slug>; set K9O_OPERATOR_TOKEN to an operator token with the PROJECT_EDITOR role or higher.
set -eu
: "${K9O_OPERATOR_TOKEN:?Set K9O_OPERATOR_TOKEN}"

curl --fail-with-body -sS -X POST \
  "<gateway-url>/@<project-slug>/extensions/logistics-route-optimization-agent/api/batches/optimize" \
  -H "Authorization: Bearer ${K9O_OPERATOR_TOKEN}" \
  -H "Content-Type: application/json" \
  -d '{
    "plans": [
      {
        "plan_id": "plan-1",
        "source": "onfleet",
        "depot": { "lat": 51.5074, "lng": -0.1278, "label": "Central depot" },
        "stops": [
          { "stop_id": "s1", "label": "Customer A", "lat": 51.5154, "lng": -0.0723, "weight_kg": 12, "window_start": "2026-03-02T09:00:00Z", "window_end": "2026-03-02T11:00:00Z", "shipment_ids": ["sh-1"], "service_minutes": 5 },
          { "stop_id": "s2", "label": "Customer B", "lat": 51.4994, "lng": -0.1248, "weight_kg": 30, "window_start": "2026-03-02T09:00:00Z", "window_end": "2026-03-02T12:00:00Z", "shipment_ids": ["sh-2"], "service_minutes": 5 },
          { "stop_id": "s3", "label": "Customer C", "lat": 51.5136, "lng": -0.0709, "weight_kg": 8, "window_start": "2026-03-02T09:30:00Z", "window_end": "2026-03-02T11:00:00Z", "shipment_ids": ["sh-3"], "service_minutes": 5 }
        ],
        "vehicle": { "vehicle_id": "van-7", "capacity_kg": 400, "max_leg_minutes": 45, "hazmat_class": null },
        "horizon_start": "2026-03-02T08:00:00Z",
        "horizon_end": "2026-03-02T18:00:00Z"
      }
    ]
  }'
```

Next: the [usage guide](usage-guide.md) and the [snippets](snippets/).

## 2. What it does and does not do

It does:

- Optimize 1 to 25 route plans in one call (a lower cap can be set in the install settings) (`POST /batches/optimize`). A plan is one vehicle, one depot and 1 to 100 stops, each with a location, a weight, a time window, shipment ids and a service time.
- Return, for each plan, the stop order, minutes per leg, total minutes, shipment groups that could be combined, constraint warnings and a confidence from 0 to 1.
- Compute the distance itself: great-circle kilometres from the depot through the stops in route order, with no return leg, rounded to 2 decimals.
- Discard a route whose visited stops weigh more than the vehicle's capacity (`LOGISTICS_ROUTE_OPTIMIZATION_AGENT_CAPACITY_INVARIANT_VIOLATED`).
- Queue each route as a proposal. A route exists as a stored record only after an admin approves it in the platform approval queue.
- Read approved routes back by batch, with a batch summary.
- Re-solve an approved route after a disruption (`traffic`, `vehicle_breakdown`, `customer_cancel`, `weather`, `capacity_change`). The result is a new proposal that replaces the old route once it is approved.
- Erase every approved route of one plan (`PROJECT_ADMIN`).
- Answers the platform's subject-erasure call (`POST /erasure`, platform only). The agent holds no email address and no platform user id, so it cannot match an erased subject to a document and erases nothing there. The answer says so: `deleted` 0 and `not_found` 1 (the `route_plans` collection). Erase a plan's routes with the `DELETE` route above.

It does not:

- Receive webhooks. It takes the plans in the request body. It does not listen to any dispatch or shipping system and does not pull stops from a source.
- Run on a schedule. Send plans when you want them optimized.
- Approve anything by itself. Every optimize and every reroute answers `queued` and waits for an admin to approve it in the platform approval queue.
- Dispatch drivers or change a vehicle. It only proposes a stop order.
- Use road, traffic or weather data. The minutes per leg are the model's estimate from the coordinates, weights and windows you send.
- Check time windows, the longest leg or hazmat class itself. They are sent to the model, and the warnings in `constraint_violations` are the model's. The only constraint the agent enforces is vehicle capacity.
- Require a route to visit every stop. The answer must name known stops, each once; a stop can be left out.
- Plan a fleet. Each plan has one vehicle; it does not assign stops across vehicles.
- Know which stops of a route have been served. A reroute re-sequences every stop of the stored plan.
- Take the model or the objective from a request. It uses the model the `default_inference_model` install setting names (`phi-3-mini` unless you change it) and the objective the `optimisation_objective` setting names; a `model` or `objective` field in a body is ignored.
- Provide a Console page. Its only surface is the 5 routes in the API reference. With the `audit_inference_execution_enabled` setting on, each model call tries to emit one audit event; the platform does not store extension audit events yet, so none is written today.
- Remove proposals that wait for approval. Erasure reaches approved records only.

### How a route moves

1. `optimize` sends each plan to `phi-3-mini`, checks the answer, and sends one proposal per plan to the `route_plans` collection. All proposals of one call share a `batch_id`.
2. An admin approves or rejects each proposal in the platform approval queue. A rejected proposal never becomes a record.
3. Once approved, the route is returned by the batch status and the route list.
4. `reroute` reads an approved route's stored plan, solves it again, and queues a new route whose `supersedes` is the old route's id. When the new route is approved, the old route is hidden from the status and the list. It stays in the collection until you erase the plan.

## 3. Requirements

| Need | Detail |
|---|---|
| Project | A project with the extension installed. |
| Caller | An operator token: the access token from a Console sign-in or from CLI device login. A personal access token is refused. Optimize and reroute need the `PROJECT_EDITOR` role or higher. Reads need `PROJECT_VIEWER`. Erase needs `PROJECT_ADMIN`. |
| Approver | An administrator of the project to approve each proposal in the platform approval queue. |
| Model | The model the install settings name (`phi-3-mini` unless changed) available to the project's model service. |
| Grants | `documents propose`, `documents read` and `documents delete` on `route_plans`; `ai generate`. |
| To run the snippets | `curl`. |

## 4. Install and configure

Install the extension in the project from the catalogue. It has no setting and no flag. Everything is in the request: the depot, the stops and the vehicle.

## 5. Troubleshooting

| You see | Cause | Fix |
|---|---|---|
| 404 `LOGISTICS_ROUTE_OPTIMIZATION_AGENT_BATCH_NOT_FOUND` right after optimize | No proposal of the batch has been approved yet. | Approve them in Approvals, then read again. |
| A result with `status: "failed"` and code `..._CAPACITY_INVARIANT_VIOLATED` | The stops the route visits weigh more than `capacity_kg`. | Use a larger vehicle or split the plan. |
| A result with code `..._MODEL_OUTPUT_INVALID` | The model's answer broke a rule: it named an unknown or repeated stop, the leg count did not match, or the total did not match the legs. | Send the plan again. |
| `not_started` greater than 0 | The 25 s budget ran out. | Send those plans again. |
| 413 `LOGISTICS_ROUTE_OPTIMIZATION_AGENT_BATCH_TOO_LARGE` | More plans than the cap (25, or the lower `max_plans_per_batch` setting). | Split the batch. |
| 503 `LOGISTICS_ROUTE_OPTIMIZATION_AGENT_SETTINGS_UNAVAILABLE` | The install settings could not be read, or one is outside its bounds. Nothing was sent to the model. | Correct the setting in the install settings, then send again. |
| 409 `LOGISTICS_ROUTE_OPTIMIZATION_AGENT_SETTING_REFUSES_OPTIMIZATION` | The default model is not on the allowed models. Nothing was sent to the model. | Add it to `inference_models_allowlist` or choose another default. |
| 409 `LOGISTICS_ROUTE_OPTIMIZATION_AGENT_ROUTE_NOT_REROUTABLE` | The route was already replaced, or it holds no stored plan. | Reroute the newer route. |
| 422 `LOGISTICS_ROUTE_OPTIMIZATION_AGENT_NO_FEASIBLE_VEHICLE` | A breakdown with no different vehicle, or a stop heavier than the vehicle. | Send `vehicle` with a different `vehicle_id` or a larger capacity. |
| 409 `LOGISTICS_ROUTE_OPTIMIZATION_AGENT_ERASE_QUEUED` | A project approval policy queued the delete. The erasure is not complete. | Approve the queued deletion, then call again. |

Every code, with its status and reasons, is in the [API reference](api-reference.md#4-errors).

## 6. What it stores and where it sends data

Stored, in the agent's own collection `route_plans`, one document per approved route:

| Field | Holds |
|---|---|
| `route_id`, `batch_id`, `plan_id`, `source`, `vehicle_id` | The ids and the source you sent. |
| `route_order`, `leg_minutes`, `total_minutes` | The sequence and the minutes. |
| `consolidation_suggestions`, `constraint_violations`, `route_confidence` | The model's suggestions, warnings and confidence. |
| `total_distance_km` | The distance the agent computed. |
| `route_model`, `route_at` | The model used (`phi-3-mini` unless changed), and when the route was generated (ISO 8601 timestamp). |
| `depot`, `stops`, `vehicle`, `horizon_start`, `horizon_end` | The plan you sent, kept so a reroute can read it back. This includes each stop's label, coordinates, weight, time window, shipment ids and service time. |
| `supersedes`, `reroute_reason`, `reroute_affected_stop` | Present on a rerouted route. |

The list and status routes do not return the stored plan. Records stay until you erase them by plan id; no schedule removes them. Erasing a plan also removes its rerouted versions.

**Erasing a person's data.** Documents are keyed by the plan id you chose, not by an email address or a platform user id, so the platform's subject-erasure process cannot find a person's stops by itself. When it runs, it calls `POST /erasure`; the agent answers `status: done` with `deleted: 0` and `not_found: 1`, so the receipt shows that nothing was matched. Erase each plan that holds that person's stops with `DELETE /plans/<plan-id>/routes`.

Sent out: one call to the project's model service per plan, with the plan id, source, depot label and coordinates, vehicle id, capacity, longest leg and hazmat class, the horizon, the total weight, and each stop's id, label, coordinates, weight, window, service time and shipment ids. The agent calls no host of its own and needs no outbound allow-list entry. The proposal carries the stored fields above and a one-line rationale.

## 7. Limits

| Limit | Value |
|---|---|
| Plans per batch | 1 to 25; more than 25, or more than the install setting `max_plans_per_batch`, is 413 |
| Stops per plan | 1 to 100 |
| `shipment_ids` per stop | up to 100 entries of 1 to 128 characters |
| Ids (`plan_id`, `stop_id`, `vehicle_id`) | 1 to 128 characters; `stop_id` is unique within a plan |
| `source` | 1 to 64 characters |
| `label`, `depot.label` | up to 200 characters |
| `hazmat_class` | `null` or 1 to 64 characters |
| `capacity_kg`, `max_leg_minutes` | greater than 0 |
| Model calls running at once in a batch | 5 |
| Time budget of one batch | 25 s. No new plan starts when less than 8 s of the budget is left; those plans return `not_started`. |
| Consolidation suggestions per route | up to 10 |
| Attempts per plan | 1: a failed plan is not retried |
| Route list | 50 by default, 500 at most; no cursor |
| Batch status | counts at most 500 approved routes of the batch |
| Erase | removes up to 5000 records per call; call again for more |

The agent sets no rate limit of its own.

## 8. Placeholders

Placeholders used in the snippets:

| Placeholder | Meaning |
|---|---|
| `<gateway-url>` | The base address of your gateway. |
| `<project-slug>` | The slug of the project the extension is installed in. |
| `K9O_OPERATOR_TOKEN` | Environment variable that holds an operator token. The snippets send it as a bearer token. |
| `<batch-id>` | The `batch_id` returned by `optimize`. |
| `<route-id>` | A `route_id` returned by `optimize` or `reroute`. |

Every route is at `<gateway-url>/@<project-slug>/extensions/logistics-route-optimization-agent/api`.

The snippets read these environment variables:

| Variable | Value |
|---|---|
| `K9O_GATEWAY_URL` | The value of `<gateway-url>`. |
| `K9O_PROJECT_SLUG` | The value of `<project-slug>`. |
| `K9O_OPERATOR_TOKEN` | An operator token for the project. |

## 9. Where to go next

- [Usage guide](usage-guide.md): optimize the first plans, approve them, read them back, reroute after a disruption, erase a plan.
- [API reference](api-reference.md): every route, collection, setting and error.
