#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
: "${PROJECT_ID:=quick-formula-457319-q3}" "${ZONE:=us-central1-a}"
: "${COURSE_CLIENT:?Set COURSE_CLIENT to the original course-provided Mac executable}"
export CLOUDSDK_CORE_PROJECT="$PROJECT_ID"
gcloud container clusters get-credentials hw9-gke --zone="$ZONE"
IP=$(kubectl -n hw9 get svc/web -o jsonpath='{.status.loadBalancer.ingress[0].ip}')
[[ "$IP" =~ ^[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+$ ]]
WORK=$(mktemp -d)
trap 'rm -rf "$WORK"' EXIT
python3 scripts/extract_course_client.py "$COURSE_CLIENT" --output "$WORK/client.b64"
python3 -m base64 -d "$WORK/client.b64" > "$WORK/http-client.pyc"
gcloud compute scp "$WORK/http-client.pyc" hw9-client:~/http-client.pyc --zone="$ZONE" --quiet
gcloud compute ssh hw9-client --zone="$ZONE" --quiet --command="set -eo pipefail; hostname; python3 --version; python3 -c 'import certifi' || (sudo apt-get update -qq && sudo apt-get install -y python3-certifi); date -u; python3 -u http-client.pyc --domain '$IP' --bucket none --webdir none --num_requests 350 --index 11999 --port 80 --random 528 --timeout 30 --verbose | awk '/^Requesting[[:space:]]|^[1-5][0-9][0-9] [A-Za-z]/'; date -u"
