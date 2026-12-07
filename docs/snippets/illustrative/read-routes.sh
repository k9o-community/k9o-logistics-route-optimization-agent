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
