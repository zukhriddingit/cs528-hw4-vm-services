resource "random_id" "suffix" { byte_length = 3 }
resource "google_storage_bucket" "code" {
  name                        = "${var.project}-hw10-${random_id.suffix.hex}"
  location                    = var.data_region
  uniform_bucket_level_access = true
  public_access_prevention    = "enforced"
  soft_delete_policy { retention_duration_seconds = 0 }
}
resource "google_storage_bucket_object" "app" {
  for_each       = fileset("${path.module}/app", "*")
  bucket         = google_storage_bucket.code.name
  name           = each.value
  source         = "${path.module}/app/${each.value}"
  detect_md5hash = filemd5("${path.module}/app/${each.value}")
}
resource "google_service_account" "app" {
  for_each     = toset(["web", "listener"])
  account_id   = "hw10-${each.key}"
  display_name = "HW10 ${each.key}"
}
resource "google_storage_bucket_iam_member" "code" {
  for_each = google_service_account.app
  bucket   = google_storage_bucket.code.name
  role     = "roles/storage.objectViewer"
  member   = "serviceAccount:${each.value.email}"
}
resource "google_storage_bucket_iam_member" "pages" {
  bucket = var.pages_bucket
  role   = "roles/storage.objectViewer"
  member = "serviceAccount:${google_service_account.app["web"].email}"
}
resource "google_project_iam_member" "web" {
  for_each = toset(["roles/cloudsql.client", "roles/logging.logWriter"])
  project  = var.project
  role     = each.value
  member   = "serviceAccount:${google_service_account.app["web"].email}"
}
resource "google_pubsub_topic" "denials" { name = "hw10-denials" }
resource "google_pubsub_subscription" "listener" {
  name  = "hw10-denials-sub"
  topic = google_pubsub_topic.denials.id
}
resource "google_pubsub_topic_iam_member" "publish" {
  topic  = google_pubsub_topic.denials.name
  role   = "roles/pubsub.publisher"
  member = "serviceAccount:${google_service_account.app["web"].email}"
}
resource "google_pubsub_subscription_iam_member" "consume" {
  subscription = google_pubsub_subscription.listener.name
  role         = "roles/pubsub.subscriber"
  member       = "serviceAccount:${google_service_account.app["listener"].email}"
}
