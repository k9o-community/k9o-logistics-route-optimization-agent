# Usage guide: Logistics Route Optimization Agent

For integrators and operators. Each task starts from a project with the extension installed and ends in a result you can check. Placeholders: `<gateway-url>`, `<project-slug>`, `<batch-id>`, `<route-id>`, and the environment variable `K9O_OPERATOR_TOKEN` (an operator token). Routes, fields and errors are in the [API reference](api-reference.md).

Operators reach this extension only through the extension forwarder, signed in with a Console or CLI session. A personal access token is refused.

## Contents

0. [Create the collections](#create-the-collections)
1. [Optimize the first plans and read the proposals](#1-optimize-the-first-plans-and-read-the-proposals)
2. [Approve the proposals and read the batch](#2-approve-the-proposals-and-read-the-batch)
3. [Reroute after a disruption](#3-reroute-after-a-disruption)
4. [Change what the agent is told](#4-change-what-the-agent-is-told)
5. [Erase a plan's routes](#5-erase-a-plans-routes)

A concept first: every result of this agent is a proposal. A proposal is a change waiting for an admin to approve it in the platform approval queue. Until then it is not stored, and the read routes do not return it.

## Create the collections

The agent stores and reads its routes in one collection, `route_plans`. An operator creates it in the Console (Data > Collections) before the first call. The extension does not create it. Until it exists, every route that reads, proposes into or erases from it answers 409 `COLLECTION_MISSING` with the collection name in `collection`. The manifest grants `propose`, `read` and `delete` on `route_plans` and nothing else.

## 1. Optimize the first plans and read the proposals

**Goal**: Send two route plans and see which routes are proposed and which fail.

**Before you start**

- The extension is installed in the project and the `route_plans` collection exists ([Create the collections](#create-the-collections)).
- You hold an operator token with the `PROJECT_EDITOR` role or higher, in `K9O_OPERATOR_TOKEN`.
- An administrator of the project can approve the proposals (task 2).
- Each plan has one depot, one vehicle and 1 to 100 stops. Every stop has a location, a weight in kilograms, a time window and the shipment ids delivered there.

**Steps**

1. Call [`POST /batches/optimize`](api-reference.md#post-batchesoptimize) with two plans: `plan-1` (3 stops, a 400 kg van) and `plan-2` (2 stops of 80 kg and 40 kg, a 100 kg van). Each plan carries the fields listed in the reference. The call is shown in `snippets/illustrative/optimize-routes.sh` (curl twin: `snippets/illustrative/optimize-routes.sh`, which sends the first plan only).
2. Read the answer: status 200 with `batch_id`, `plan_count`, `succeeded`, `failed`, `not_started` and one entry in `results` per plan. A successful plan has `route_id`, `status`, `route_order`, `leg_minutes`, `total_minutes`, `total_distance_km`, `consolidation_suggestions`, `constraint_violations` and `confidence`; a failed plan has `code`. The fields are in the [reference](api-reference.md#post-batchesoptimize).
3. Keep the `batch_id` and each `route_id`. Read `constraint_violations` as the model's warnings: the agent does not check windows itself.

**Check**: the call is 200 and `succeeded + failed + not_started` equals `plan_count`. Each `queued` result has a proposal for `route_plans` in Approvals. A plan whose route visits more weight than its vehicle holds fails with `LOGISTICS_ROUTE_OPTIMIZATION_AGENT_CAPACITY_INVARIANT_VIOLATED`; here that is `plan-2`, whose stops weigh 120 kg against 100 kg.

**When it goes wrong**

- 400 `K9O_VALIDATION_ERROR`: the text names the plan and field, for example `plans[0]: depot.lat must be a number from -90 to 90`. Fix that field.
- 413 `LOGISTICS_ROUTE_OPTIMIZATION_AGENT_BATCH_TOO_LARGE`: more plans than the cap (25, or the lower `max_plans_per_batch` install setting). Split the call.
- 503 `LOGISTICS_ROUTE_OPTIMIZATION_AGENT_SETTINGS_UNAVAILABLE`: the install settings could not be read, or one is outside its bounds. Nothing was sent to the model. Correct the setting, then send again.
- 409 `LOGISTICS_ROUTE_OPTIMIZATION_AGENT_SETTING_REFUSES_OPTIMIZATION`: the default model is not on the allowed models. Add it to `inference_models_allowlist` or choose another default.
- A result with `..._MODEL_OUTPUT_INVALID`, `..._INFERENCE_FAILED` or `..._WRITE_FAILED`: send that plan again. It is not retried inside the call.

**Next**: approve the proposals (task 2).

## 2. Approve the proposals and read the batch

**Goal**: Turn the proposals into stored routes and read them back.

**Before you start**: a batch from task 1, and an administrator of the project to approve.

**Steps**

1. An admin opens the platform approval queue in the Console and approves the proposal for each route.
2. Read the batch with [`GET /batches/:batch_id/status`](api-reference.md#get-batchesbatch_idstatus) and [`GET /routes`](api-reference.md#get-routes), using your `<batch-id>` (snippet: `snippets/illustrative/read-routes.sh`, curl twin: `snippets/illustrative/read-routes.sh`). Before approval the status route answers 404 `LOGISTICS_ROUTE_OPTIMIZATION_AGENT_BATCH_NOT_FOUND` and the list has no items. After approval the status route answers 200 with `approved_route_count`, `stop_count`, `total_duration_min`, `total_distance_km` and `latest_approved_route_at`, and the list returns the routes in `items`.

   `snippets/illustrative/read-routes.sh`

   Illustrative: shows the shape of the call. Replace the placeholders for your project.

   ```sh
   #!/bin/sh
   # Read a batch's summary and its approved routes.
   # Fill in <gateway-url>, <project-slug> and <batch-id>; set K9O_OPERATOR_TOKEN to an operator token with the PROJECT_VIEWER role or higher.
   set -eu
   : "${K9O_OPERATOR_TOKEN:?Set K9O_OPERATOR_TOKEN}"
   BASE="<gateway-url>/@<project-slug>/extensions/logistics-route-optimization-agent/api"

   curl --fail-with-body -sS "${BASE}/batches/<batch-id>/status" \
     -H "Authorization: Bearer ${K9O_OPERATOR_TOKEN}"

   curl --fail-with-body -sS "${BASE}/routes?batch_id=<batch-id>&limit=10" \
     -H "Authorization: Bearer ${K9O_OPERATOR_TOKEN}"
   ```

**Check**: `approved_route_count` equals the number of routes you approved. The stored plan (stops and depot) is not in the list; it stays in the collection for rerouting.

**When it goes wrong**

- 404 after approval: the id is not the `batch_id` from the optimize answer, or the proposals were rejected. A rejected proposal never becomes a route; send the plan again.
- 502 `..._READ_FAILED`: send the read again.

**Next**: reroute after a disruption (task 3).

## 3. Reroute after a disruption

**Goal**: Re-solve an approved route when a customer cancels a stop, and replace the old route.

**Before you start**: an approved route (task 2) and the `PROJECT_EDITOR` role.

**Steps**

1. Call [`POST /routes/reroute`](api-reference.md#post-routesreroute) (snippet: `snippets/illustrative/reroute-route.sh`, curl twin: `snippets/illustrative/reroute-route.sh`) with your `<route-id>`. It cancels stop `s2`. The agent reads the route's stored plan, removes `s2`, and asks the model for a new sequence of the remaining stops.

   `snippets/illustrative/reroute-route.sh`

   Illustrative: shows the shape of the call. Replace the placeholders for your project.

   ```sh
   #!/bin/sh
   # Re-solve one approved route after a customer cancels a stop.
   # Fill in <gateway-url>, <project-slug> and <route-id>; set K9O_OPERATOR_TOKEN to an operator token with the PROJECT_EDITOR role or higher.
   set -eu
   : "${K9O_OPERATOR_TOKEN:?Set K9O_OPERATOR_TOKEN}"

   curl --fail-with-body -sS -X POST \
     "<gateway-url>/@<project-slug>/extensions/logistics-route-optimization-agent/api/routes/reroute" \
     -H "Authorization: Bearer ${K9O_OPERATOR_TOKEN}" \
     -H "Content-Type: application/json" \
     -d '{ "route_id": "<route-id>", "reason": "customer_cancel", "affected_stop_id": "s2" }'
   ```

2. Read the answer (status 200): `route_id` (the new route), `supersedes` (the old one), `batch_id`, `plan_id`, `vehicle_id`, `status` `queued`, `reason`, and the route fields as in `optimize`. The fields are in the [reference](api-reference.md#post-routesreroute).
3. An admin approves the new route in the platform approval queue. From then on the status and the list leave out the old route and return the new one, with `supersedes` and `reroute_reason` set.

   Other reasons: `traffic` and `weather` re-sequence the same stops with the same vehicle. `vehicle_breakdown` needs `vehicle` with a different `vehicle_id`; `capacity_change` needs `vehicle`, the new one.

**Check**: the answer is 200 with `status` `queued` and `supersedes` set to the old route. After approval, `GET /routes?batch_id=<batch-id>` lists the new route and not the old.

**When it goes wrong**

- 404 `..._ROUTE_NOT_FOUND`: the route is not approved yet.
- 409 `..._ROUTE_NOT_REROUTABLE`: an approved reroute already replaced it. Reroute the newer route. The check looks at approved routes only, so do not send a second reroute of the same route before the first is approved: both would be accepted and both listed.
- 422 `..._NO_FEASIBLE_VEHICLE`: a breakdown without a different vehicle, or a stop heavier than the vehicle. Name a vehicle that can take the stops.
- 500 `..._CAPACITY_INVARIANT_VIOLATED`: the new route's load is over the vehicle's capacity, so it was discarded. Name a larger vehicle.

**Next**: change the constraints a plan carries (task 4).

## 4. Change what the agent is told

**Goal**: Steer the routes by changing the plan you send.

**Before you start**: nothing is stored for this. The agent has no stored settings for routing. The plan is the whole instruction, and it is sent with each call.

**Steps**

1. Change the part of the plan that carries the constraint, and send it again with task 1:
   - `vehicle.capacity_kg`: the weight the visited stops must not exceed. This is the only constraint the agent enforces itself.
   - `vehicle.max_leg_minutes` and `vehicle.hazmat_class`: sent to the model, which reports a problem in `constraint_violations`.
   - `window_start` and `window_end` of a stop, `service_minutes`, and the `horizon_start` and `horizon_end` of the plan: sent to the model.
   - `shipment_ids` of each stop: the model groups them in `consolidation_suggestions`.
2. Compare `route_order`, `total_minutes` and `constraint_violations` of the two answers.

**Check**: the new answer is 200 and the result has the order and warnings you expect. Each send creates a new batch and new proposals; nothing replaces an earlier one except a reroute.

**When it goes wrong**

- `..._CAPACITY_INVARIANT_VIOLATED` after you lowered `capacity_kg`: the route visits more weight than the vehicle holds. Raise the capacity or remove stops from the plan.
- `constraint_violations` is empty although a window looks broken: the agent does not check windows. The warnings are the model's.

**Next**: erase a plan's routes (task 5).

## 5. Erase a plan's routes

**Goal**: Remove every approved route of one plan, for example to answer an erasure request.

**Before you start**: the `PROJECT_ADMIN` role. Know that proposals still waiting for approval are not reached: reject them in Approvals. Know that the stored plan, with the stops' locations and shipment ids, is removed with the route.

**Steps**

1. Call [`DELETE /plans/:plan_id/routes`](api-reference.md#delete-plansplan_idroutes) for the plan (snippet: `snippets/illustrative/erase-plan-routes.sh`, curl twin: `snippets/illustrative/erase-plan-routes.sh`). The erase matches on `plan_id`, so rerouted versions go too.

   `snippets/illustrative/erase-plan-routes.sh`

   Illustrative: shows the shape of the call. Replace the placeholders for your project.

   ```sh
   #!/bin/sh
   # Erase every approved route of one plan.
   # Fill in <gateway-url> and <project-slug>; set K9O_OPERATOR_TOKEN to an operator token with the PROJECT_ADMIN role.
   set -eu
   : "${K9O_OPERATOR_TOKEN:?Set K9O_OPERATOR_TOKEN}"

   curl --fail-with-body -sS -X DELETE \
     "<gateway-url>/@<project-slug>/extensions/logistics-route-optimization-agent/api/plans/plan-1/routes" \
     -H "Authorization: Bearer ${K9O_OPERATOR_TOKEN}"
   ```

2. Read the answer (status 200): `plan_id` and `deleted`. `deleted` counts every approved record of the plan, rerouted versions included.
3. Read the batch status. It answers 404 once no approved route of the batch is left.

**Check**: `deleted` is the number of records removed. A second erase answers `"deleted": 0`.

**When the platform erases a person.** The platform calls `POST /erasure`. The agent keys its documents by the plan id you chose, so it cannot match the person to a document and answers `deleted: 0` and `not_found: 1`: the receipt shows nothing was matched, not that the data is gone. Run this task for each plan that holds that person's stops.

**When it goes wrong**

- 409 `LOGISTICS_ROUTE_OPTIMIZATION_AGENT_ERASE_QUEUED`: a project approval policy queued the delete, so nothing was removed by it and the erasure is not complete. Approve the queued deletion or lift the policy, then call again; running it again is safe.
- 502 `..._ERASE_FAILED`: it failed part way. Call again; records already deleted stay deleted.
