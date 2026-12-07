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
