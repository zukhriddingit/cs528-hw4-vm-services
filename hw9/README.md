# Homework 9 · File service on GKE

The Homework 4 Flask app reads numbered HTML objects under `pages/`. The GKE pod publishes denied-country requests to Pub/Sub. The Homework 4 subscriber runs as a systemd service on a Compute Engine VM. A second VM runs the provided course client.

## Deploy

From the repository root, run the following on a workstation with Docker Buildx, kubectl, Python 3, gcloud and the GKE authentication plugin. The authenticated Google Cloud account needs permission to provision the resources and grant the IAM roles used by the script. The existing bucket uses uniform bucket-level access.

```bash
cd hw9
export PROJECT_ID=quick-formula-457319-q3 ZONE=us-central1-a BUCKET_NAME=cloud_hw2_bucket
gcloud auth login
gcloud components install gke-gcloud-auth-plugin
./scripts/deploy.sh
IP=$(kubectl -n hw9 get service web -o jsonpath='{.status.loadBalancer.ingress[0].ip}')
```

The script creates a zonal Standard cluster, configures Workload Identity Federation, builds the Linux amd64 image and pushes it to Artifact Registry. It pipes the generated deployment through `kubectl set serviceaccount` and `kubectl set env` before applying it. The dedicated Kubernetes identity can read objects in the homework bucket and publish to the homework topic. The monitor VM can consume its subscription. GKE collects structured container stdout in Cloud Logging.

## Demonstrate

```bash
./scripts/curl-demo.sh "http://$IP"
curl -i -H 'X-country: Iran' "http://$IP/0.html"
gcloud compute ssh hw9-monitor --zone="$ZONE" --command='sudo journalctl -u hw9-reporter -n 12 --no-pager'
gcloud logging read 'resource.type="k8s_container" AND resource.labels.namespace_name="hw9" AND jsonPayload.event_type:*' --project="$PROJECT_ID" --limit=20
COURSE_CLIENT="$HOME/Downloads/http-client" ./scripts/run-client.sh
```

The client command extracts the supplied macOS executable's original Python 3.12 bytecode and runs it on Ubuntu 24.04. It chooses 350 paths with seed 528 and maximum index 11999. The course binary itself is distributed by the instructor.

For a fresh installation, upload the demonstration page to an unused numbered object. The generation precondition protects an existing object. The recorded run used 900000009.html.

```bash
gcloud storage cp --if-generation-match=0 --content-type=text/html scripts/browser-demo.html "gs://$BUCKET_NAME/pages/900000009.html"
echo "http://$IP/900000009.html"
```

Open that URL and select **Send five requests**. Each row comes from a same-origin browser fetch. To use an authenticated tunnel, run `kubectl -n hw9 port-forward service/web 18660:80` and open `http://127.0.0.1:18660/900000009.html`. For deployment views, open Kubernetes Engine → Workloads → web, and Services & Ingress → web.

## After grading

The cluster, load balancer and VMs incur ongoing charges while running. To retire this deployment, delete the web LoadBalancer Service first. Then delete the hw9-gke cluster, hw9-client and hw9-monitor VMs, and the dedicated Artifact Registry repository, Pub/Sub resources and IAM bindings if they are no longer needed. Keep the shared homework bucket for future work.
