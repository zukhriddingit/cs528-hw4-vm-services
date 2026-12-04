#!/usr/bin/env python3
"""Return Google Cloud's actual per-VM health states for the regional backend."""
import json
import os
import subprocess
import time

PROJECT = os.environ["PROJECT_ID"]
REGION = os.environ.get("REGION", "us-west1")


def states():
    cmd = ["gcloud", "compute", "backend-services", "get-health", "hw10-backend",
           "--region", REGION, "--project", PROJECT, "--format=json"]
    groups = json.loads(subprocess.check_output(cmd, text=True))
    return {node["instance"].split("/")[-1]: node["healthState"]
            for group in groups for node in group.get("status", {}).get("healthStatus", [])}


if __name__ == "__main__":
    for attempt in range(120):
        result = states()
        if result == {"hw10-web-a": "HEALTHY", "hw10-web-b": "HEALTHY"}:
            print(json.dumps(result, indent=2))
            break
        time.sleep(5)
    else:
        raise SystemExit(f"Backends did not both become healthy: {result}")
