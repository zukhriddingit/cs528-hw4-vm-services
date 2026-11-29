#!/usr/bin/env bash
# Run from a workstation with gcloud, its GKE auth plugin, Docker Buildx and kubectl.
set -euo pipefail
cd "$(dirname "$0")/.."
: "${PROJECT_ID:=quick-formula-457319-q3}" "${ZONE:=us-central1-a}" "${BUCKET_NAME:=cloud_hw2_bucket}"
REGION=${ZONE%-*}
export CLOUDSDK_CORE_PROJECT="$PROJECT_ID"
CLUSTER=hw9-gke
REPO=hw9-images
TOPIC=hw9-forbidden
SUB=hw9-forbidden-sub
NODE="hw9-node@${PROJECT_ID}.iam.gserviceaccount.com"
MONITOR="hw9-monitor@${PROJECT_ID}.iam.gserviceaccount.com"
gcloud services enable container.googleapis.com compute.googleapis.com artifactregistry.googleapis.com pubsub.googleapis.com iamcredentials.googleapis.com logging.googleapis.com
gcloud storage objects describe "gs://$BUCKET_NAME/pages/0.html" --format='value(size)'
for sa in hw9-node hw9-monitor; do
  gcloud iam service-accounts describe "$sa@$PROJECT_ID.iam.gserviceaccount.com" >/dev/null 2>&1 ||
    gcloud iam service-accounts create "$sa"
done
# Newly created service accounts can take a moment to become visible to IAM.
retry_iam() {
  local delay
  for delay in 3 6 12 24; do
    "$@" && return 0
    sleep "$delay"
  done
  "$@"
}
retry_iam gcloud projects add-iam-policy-binding "$PROJECT_ID" --member="serviceAccount:$NODE" --role=roles/container.defaultNodeServiceAccount --condition=None --format=none
gcloud artifacts repositories describe "$REPO" --location="$REGION" >/dev/null 2>&1 ||
  gcloud artifacts repositories create "$REPO" --location="$REGION" --repository-format=docker
gcloud artifacts repositories add-iam-policy-binding "$REPO" --location="$REGION" --member="serviceAccount:$NODE" --role=roles/artifactregistry.reader --format=none
gcloud pubsub topics describe "$TOPIC" >/dev/null 2>&1 || gcloud pubsub topics create "$TOPIC"
gcloud pubsub subscriptions describe "$SUB" >/dev/null 2>&1 || gcloud pubsub subscriptions create "$SUB" --topic="$TOPIC"
gcloud pubsub subscriptions add-iam-policy-binding "$SUB" --member="serviceAccount:$MONITOR" --role=roles/pubsub.subscriber --format=none
gcloud compute instances describe hw9-monitor --zone="$ZONE" >/dev/null 2>&1 ||
  gcloud compute instances create hw9-monitor --zone="$ZONE" --machine-type=e2-micro --image-family=debian-12 --image-project=debian-cloud --service-account="$MONITOR" --scopes=cloud-platform --metadata="project-id=$PROJECT_ID,subscription-id=$SUB" --metadata-from-file=startup-script=scripts/start-monitor.sh,reporter-code=monitor/main.py,reporter-requirements=monitor/requirements.txt
gcloud compute instances describe hw9-client --zone="$ZONE" >/dev/null 2>&1 ||
  gcloud compute instances create hw9-client --zone="$ZONE" --machine-type=e2-micro --image-family=ubuntu-2404-lts-amd64 --image-project=ubuntu-os-cloud --no-service-account --no-scopes

gcloud container clusters describe "$CLUSTER" --zone="$ZONE" >/dev/null 2>&1 ||
  gcloud container clusters create "$CLUSTER" --zone="$ZONE" --num-nodes=1 --machine-type=e2-standard-2 --disk-size=30 --disk-type=pd-balanced --enable-ip-alias --workload-pool="$PROJECT_ID.svc.id.goog" --workload-metadata=GKE_METADATA --service-account="$NODE" --scopes=cloud-platform --logging=SYSTEM,WORKLOAD --release-channel=regular --quiet
gcloud container clusters get-credentials "$CLUSTER" --zone="$ZONE"
NUMBER=$(gcloud projects describe "$PROJECT_ID" --format='value(projectNumber)')
PRINCIPAL="principal://iam.googleapis.com/projects/$NUMBER/locations/global/workloadIdentityPools/$PROJECT_ID.svc.id.goog/subject/ns/hw9/sa/web"
retry_iam gcloud storage buckets add-iam-policy-binding "gs://$BUCKET_NAME" --member="$PRINCIPAL" --role=roles/storage.objectViewer --format=none
gcloud pubsub topics add-iam-policy-binding "$TOPIC" --member="$PRINCIPAL" --role=roles/pubsub.publisher --format=none
REGISTRY="$REGION-docker.pkg.dev"
IMAGE="$REGISTRY/$PROJECT_ID/$REPO/web:$(date -u +%Y%m%d%H%M%S)"
gcloud auth configure-docker "$REGISTRY" --quiet
docker buildx build --platform linux/amd64 --push --tag "$IMAGE" web

kubectl create namespace hw9 --dry-run=client -o json | kubectl apply -f -
kubectl -n hw9 create serviceaccount web --dry-run=client -o json | kubectl apply -f -
kubectl -n hw9 create deployment web --image="$IMAGE" --port=8080 --dry-run=client -o json |
  kubectl set serviceaccount --local -f - web -o json |
  kubectl set env --local -f - "PROJECT_ID=$PROJECT_ID" "BUCKET_NAME=$BUCKET_NAME" "TOPIC_ID=$TOPIC" -o json |
  kubectl apply -f -
kubectl -n hw9 rollout status deployment/web --timeout=8m
kubectl -n hw9 expose deployment web --type=LoadBalancer --port=80 --target-port=8080 --dry-run=client -o json | kubectl apply -f -
kubectl -n hw9 wait --for=jsonpath='{.status.loadBalancer.ingress[0].ip}' service/web --timeout=8m
kubectl -n hw9 get deploy,pods,svc -o wide
