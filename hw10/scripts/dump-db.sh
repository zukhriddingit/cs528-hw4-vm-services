#!/usr/bin/env bash
# Read-only, repeatable snapshot of both tables using the web VM's existing SQL connection.
set -euo pipefail
: "${PROJECT_ID:?Set PROJECT_ID}"
region=${REGION:-us-west1}
gcloud compute ssh hw10-web-b --zone="$region-b" --project="$PROJECT_ID" --tunnel-through-iap --quiet --command="sudo -u www-data bash -c 'set -a; source /etc/hw10/app.env; cd /opt/hw10; exec venv/bin/python database.py dump'"
