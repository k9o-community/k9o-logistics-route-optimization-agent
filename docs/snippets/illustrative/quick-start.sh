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
