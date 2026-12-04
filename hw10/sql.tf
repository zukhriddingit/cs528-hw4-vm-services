resource "google_sql_database_instance" "db" {
  name                = "hw10-sql-${random_id.suffix.hex}"
  database_version    = "POSTGRES_15"
  region              = var.data_region
  deletion_protection = false
  settings {
    tier              = "db-f1-micro"
    edition           = "ENTERPRISE"
    availability_type = "ZONAL"
    disk_size         = 10
    disk_type         = "PD_SSD"
    backup_configuration { enabled = false }
    ip_configuration {
      ipv4_enabled = true
      ssl_mode     = "ENCRYPTED_ONLY"
    }
  }
}
resource "google_sql_database" "requests" {
  # Drop the database and its owned tables before deleting its PostgreSQL role.
  depends_on = [google_sql_user.app]
  name       = "hw10"
  instance   = google_sql_database_instance.db.name
}
resource "random_password" "db" {
  length  = 32
  special = false
}
resource "google_sql_user" "app" {
  instance = google_sql_database_instance.db.name
  name     = "hw10_app"
  password = random_password.db.result
}
resource "google_secret_manager_secret" "db" {
  secret_id = "hw10-db-password"
  replication {
    auto {}
  }
}
resource "google_secret_manager_secret_version" "db" {
  secret      = google_secret_manager_secret.db.id
  secret_data = random_password.db.result
}
resource "google_secret_manager_secret_iam_member" "web" {
  secret_id = google_secret_manager_secret.db.id
  role      = "roles/secretmanager.secretAccessor"
  member    = "serviceAccount:${google_service_account.app["web"].email}"
}
