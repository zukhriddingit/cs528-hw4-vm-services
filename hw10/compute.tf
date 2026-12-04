resource "google_compute_network" "lab" {
  name                    = "hw10-net"
  auto_create_subnetworks = false
}
resource "google_compute_subnetwork" "lab" {
  name          = "hw10-subnet"
  region        = var.region
  network       = google_compute_network.lab.id
  ip_cidr_range = "10.210.0.0/24"
}
resource "google_compute_address" "client" {
  name   = "hw10-client-ip"
  region = var.region
}
resource "google_compute_address" "lb" {
  name   = "hw10-lb-ip"
  region = var.region
}
resource "google_compute_firewall" "iap" {
  name          = "hw10-iap-ssh"
  network       = google_compute_network.lab.name
  source_ranges = ["35.235.240.0/20"]
  target_tags   = ["hw10-ssh"]
  allow {
    protocol = "tcp"
    ports    = ["22"]
  }
}
resource "google_compute_firewall" "web" {
  name          = "hw10-web"
  network       = google_compute_network.lab.name
  source_ranges = ["35.191.0.0/16", "209.85.152.0/22", "209.85.204.0/22", "130.211.0.0/22", "${google_compute_address.client.address}/32", "10.210.0.10/32"]
  target_tags   = ["hw10-web"]
  allow {
    protocol = "tcp"
    ports    = ["8080"]
  }
}
locals {
  startup = file("${path.module}/scripts/startup.sh")
  common = {
    project-id  = var.project
    code-bucket = google_storage_bucket.code.name
  }
}
resource "google_compute_instance" "web" {
  for_each     = local.zones
  name         = "hw10-web-${each.key}"
  zone         = each.value
  machine_type = "e2-small"
  tags         = ["hw10-ssh", "hw10-web"]
  boot_disk {
    auto_delete = true
    initialize_params {
      image = "ubuntu-os-cloud/ubuntu-2404-lts-amd64"
      size  = 10
      type  = "pd-balanced"
    }
  }
  network_interface {
    subnetwork = google_compute_subnetwork.lab.id
    access_config {}
  }
  service_account {
    email  = google_service_account.app["web"].email
    scopes = ["cloud-platform"]
  }
  metadata_startup_script = local.startup
  metadata = merge(local.common, {
    app-role       = "web"
    bucket-name    = var.pages_bucket
    topic-id       = google_pubsub_topic.denials.name
    sql-instance   = google_sql_database_instance.db.connection_name
    db-name        = google_sql_database.requests.name
    db-user        = google_sql_user.app.name
    secret-version = google_secret_manager_secret_version.db.name
  })
  depends_on = [google_storage_bucket_object.app, google_storage_bucket_iam_member.code, google_storage_bucket_iam_member.pages, google_secret_manager_secret_iam_member.web, google_project_iam_member.web, google_pubsub_topic_iam_member.publish]
}
resource "google_compute_instance" "listener" {
  name         = "hw10-listener"
  zone         = local.zones.a
  machine_type = "e2-small"
  tags         = ["hw10-ssh"]
  boot_disk {
    auto_delete = true
    initialize_params {
      image = "ubuntu-os-cloud/ubuntu-2404-lts-amd64"
      size  = 10
      type  = "pd-balanced"
    }
  }
  network_interface {
    subnetwork = google_compute_subnetwork.lab.id
    network_ip = "10.210.0.10"
    access_config { nat_ip = google_compute_address.client.address }
  }
  service_account {
    email  = google_service_account.app["listener"].email
    scopes = ["cloud-platform"]
  }
  metadata_startup_script = local.startup
  metadata = merge(local.common, {
    app-role        = "listener"
    subscription-id = google_pubsub_subscription.listener.name
  })
  depends_on = [google_storage_bucket_object.app, google_storage_bucket_iam_member.code, google_pubsub_subscription_iam_member.consume]
}
