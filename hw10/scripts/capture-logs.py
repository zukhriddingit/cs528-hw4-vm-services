#!/usr/bin/env python3
"""Wait for the structured application errors from this exact database snapshot."""
import json
import os
import subprocess
import time
from datetime import datetime
from pathlib import Path

project = os.environ["PROJECT_ID"]
root = Path("evidence")
db = json.loads((root / "db-before-failover.json").read_text())
start = min(datetime.fromisoformat(row["received_at"]) for row in db["requests"])
# The first event is logged after its handler records its start time.
query = f'logName="projects/{project}/logs/hw10-web" AND jsonPayload.event_type:* AND timestamp>="{start.isoformat()}"'
for attempt in range(18):
    output = subprocess.check_output(["gcloud","logging","read",query,"--project",project,
                                      "--order=asc","--limit=100","--format=json"], text=True)
    entries = json.loads(output)
    if len(entries) == len(db["failed_requests"]):
        (root / "cloud-logs.json").write_text(output)
        print(f"Captured {len(entries)} structured application errors.")
        break
    time.sleep(5)
else:
    raise SystemExit(f"Expected {len(db['failed_requests'])} events, observed {len(entries)}")
