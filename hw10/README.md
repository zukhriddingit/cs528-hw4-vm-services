# HW10 · Terraform file service

This deployment serves the existing HW2 numbered HTML files. A regional external passthrough Network Load Balancer sends TCP/8080 connections to one web VM in each of two zones. Cloud SQL and the code bucket use data_region (us-central1 in this run). Each Gunicorn process fetches objects from GCS, writes request records to PostgreSQL 15 and publishes forbidden-country events. A third VM consumes those events and runs the course HTTP client. The firewall admits test traffic from the listener VM and Google health probes. SSH uses IAP.

## Deploy

Use Bash, gcloud, Python 3.9 or later and Terraform 1.12.2. Install the locked Google and Random providers with Terraform. Choose a billing-enabled project with an existing GCS bucket containing numbered files under `pages/`. The deploying principal must be able to create the listed resources, grant their IAM bindings, attach service accounts and SSH to the VMs through IAP. Use an isolated HW10 directory and state. The example uses an existing course project. For another project, edit the example values and export the same values below.

```bash
cd hw10
umask 077
cp terraform.tfvars.example terraform.tfvars
export PROJECT_ID=quick-formula-457319-q3 REGION=us-west1 PAGES_BUCKET=cloud_hw2_bucket
gcloud auth login
gcloud auth application-default login
gcloud services enable compute.googleapis.com sqladmin.googleapis.com pubsub.googleapis.com \
  storage.googleapis.com logging.googleapis.com secretmanager.googleapis.com iam.googleapis.com \
  cloudresourcemanager.googleapis.com iap.googleapis.com --project="$PROJECT_ID"
mkdir -p evidence
terraform init
terraform fmt -check
terraform validate
terraform plan -out=deploy.tfplan
terraform apply deploy.tfplan
terraform state list > evidence/state-before.txt
python3 scripts/inventory.py > evidence/inventory-before.json
```

The service-account permissions are scoped to the code and pages buckets, topic, subscription and secret where supported. The PostgreSQL password lives in Secret Manager and the private Terraform state/plan. Only the web identity can fetch its value at boot. Keep these local files private. Project API enablement is a shared prerequisite and stays enabled.

Both VM roles boot Ubuntu 24.04 and install the pinned Python dependencies under `/opt/hw10/venv`. Startup installs and enables either `hw10-web.service` or `hw10-listener.service`. Both web VMs run additive schema initialization before accepting requests. PostgreSQL takes a transaction-scoped advisory lock around the DDL. The second initializer waits for the first commit. Each application response writes a request and, for any non-200, a failure row within the same transaction.

## Verify responses and database

```bash
export COURSE_CLIENT="$HOME/Downloads/http-client"
bash scripts/smoke.sh
bash scripts/dump-db.sh > evidence/db-before-failover.json
gcloud logging read "logName=\"projects/$PROJECT_ID/logs/hw10-web\"" \
  --project="$PROJECT_ID" --freshness=1h --limit=100 --format=json > evidence/cloud-logs.json
```

The smoke script waits for two HEALTHY backend identities on GET /health. It runs the provided client's unmodified Python 3.12 entry point on the listener VM, sends 15 seeded requests, then runs 11 curl cases. The extractor is for the supplied macOS PyInstaller build. The test copies only its Python bytecode to the Ubuntu Python 3.12 VM. Client and curl output and listener stdout go under `evidence/`. GET /0.html and POST / with JSON `{"file":"0.html"}` return the same file. The server returns WARNING for a missing file, ERROR for each unsupported method and CRITICAL for the assignment's forbidden countries. Those denials also go to the Pub/Sub listener. Health checks bypass both application tables.

## Measure failover and preserve evidence

```bash
python3 scripts/failover.py
bash scripts/dump-db.sh > evidence/db-final.json
python3 scripts/verify.py
gcloud compute instances describe hw10-web-a --project="$PROJECT_ID" --zone="$REGION-a" --format='value(status)'
```

Capture the Compute Engine and Cloud SQL console inventories before destroy. The failover script requires two healthy backends and records a 200 from each, issues an asynchronous stop of web-a and makes fresh HTTP connections through the listener to the load balancer. It measures elapsed monotonic time from issuing the stop command and records every response, exception, timeout and backend in CSV. Its JSON records the first response in the final uninterrupted survivor sequence, the observation of exclusive health, and the three-response confirmation. Compare elapsed times against 60 seconds.

## Destroy and verify

```bash
terraform plan -destroy
terraform destroy
terraform state list > evidence/state-after.txt
python3 scripts/inventory.py > evidence/inventory-after.json
```

Review the destroy plan in the same state directory. Destroy removes the dedicated SQL instance and database, VMs and auto-delete boot disks, both reserved addresses, networking, Pub/Sub, uploaded code, temporary bucket, credentials and lab IAM grants. The HW2 bucket is an input by name. Terraform owns only the new web-reader binding on that bucket. Capture the console inventories again and verify the state is empty, all HW10 inventory lists are empty, the HW2 object is readable and the previous HW5 SQL instance retains its earlier activation policy.
