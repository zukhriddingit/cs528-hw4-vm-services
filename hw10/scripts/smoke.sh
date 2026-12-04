#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
: "${PROJECT_ID:?Set PROJECT_ID}" "${COURSE_CLIENT:?Path to the original course client}"
export REGION=${REGION:-us-west1}
mkdir -p evidence
python3 scripts/health.py | tee evidence/healthy.json
IP=$(terraform output -raw lb_ip)
common=(--project="$PROJECT_ID" --zone="$REGION-a" --tunnel-through-iap --quiet)
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
python3 scripts/extract_course_client.py "$COURSE_CLIENT" --output "$work/client.b64"
python3 -m base64 -d "$work/client.b64" > "$work/http-client.pyc"
gcloud compute scp "${common[@]}" "$work/http-client.pyc" scripts/curl.sh hw10-listener:~/
gcloud compute ssh "${common[@]}" hw10-listener --command="set -eo pipefail; hostname; python3 --version; systemctl is-active hw10-listener; python3 -u http-client.pyc --domain '$IP' --bucket none --webdir none --num_requests 15 --index 11999 --port 8080 --random 528 --timeout 8 --verbose | awk '/^Requesting[[:space:]]|^[1-5][0-9][0-9] [A-Za-z]/'" | tee evidence/client.txt
gcloud compute ssh "${common[@]}" hw10-listener --command="bash curl.sh '$IP'" | tee evidence/curl.txt
gcloud compute ssh "${common[@]}" hw10-listener --command='sudo journalctl -u hw10-listener --no-pager -o cat -n 40' > evidence/listener.txt
