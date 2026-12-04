#!/usr/bin/env python3
"""Read the live project to verify which HW10 assets exist, independently of state."""
import json
import os
import subprocess
from concurrent.futures import ThreadPoolExecutor
from datetime import datetime, timezone

project = os.environ["PROJECT_ID"]
bucket = os.environ["PAGES_BUCKET"]
commands = {
    "vms": "compute instances list",
    "boot_disks": "compute disks list",
    "snapshots": "compute snapshots list",
    "reserved_ips": "compute addresses list",
    "forwarding_rules": "compute forwarding-rules list",
    "backends": "compute backend-services list",
    "health_checks": "compute health-checks list",
    "instance_groups": "compute instance-groups list",
    "networks": "compute networks list",
    "subnets": "compute networks subnets list",
    "firewalls": "compute firewall-rules list",
    "sql_instances": "sql instances list",
    "topics": "pubsub topics list",
    "subscriptions": "pubsub subscriptions list",
    "secrets": "secrets list",
    "service_accounts": "iam service-accounts list",
    "buckets": "storage buckets list",
}


def gcloud(words, fmt):
    return subprocess.check_output(["gcloud", *words, "--project", project, "--format="+fmt], text=True)


def read(item):
    label, command = item
    key = "email" if label == "service_accounts" else "name"
    names = gcloud(command.split(), "value("+key+")").splitlines()
    return label, sorted(name for name in names if "hw10-" in name)


if __name__ == "__main__":
    with ThreadPoolExecutor(max_workers=4) as pool:
        found = dict(pool.map(read, commands.items()))
    for label, command in {
        "project_iam": ["projects", "get-iam-policy", project],
        "pages_bucket_iam": ["storage", "buckets", "get-iam-policy", "gs://"+bucket],
    }.items():
        policy = json.loads(gcloud(command, "json"))
        found[label] = [b["role"]+" "+member for b in policy["bindings"]
                        for member in b["members"] if "hw10-" in member]
    result = {"utc":datetime.now(timezone.utc).isoformat(), "hw10":found,
              "earlier_vms":gcloud(["compute","instances","list","--filter=name~^hw9"], "value(name,status)").splitlines(),
              "earlier_sql":gcloud(["sql","instances","describe","hw5-sql"], "value(name,settings.activationPolicy)").strip(),
              "earlier_object":gcloud(["storage","objects","describe","gs://"+bucket+"/pages/0.html"],
                                      "value(name,size)").strip()}
    print(json.dumps(result,indent=2))
