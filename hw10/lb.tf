resource "google_compute_instance_group" "web" {
  for_each  = google_compute_instance.web
  name      = "hw10-group-${each.key}"
  zone      = each.value.zone
  instances = [each.value.self_link]
}
resource "google_compute_region_health_check" "app" {
  region              = var.region
  name                = "hw10-health"
  check_interval_sec  = 5
  timeout_sec         = 2
  healthy_threshold   = 2
  unhealthy_threshold = 2
  http_health_check {
    port         = 8080
    request_path = "/health"
  }
}
resource "google_compute_region_backend_service" "web" {
  region                = var.region
  name                  = "hw10-backend"
  protocol              = "TCP"
  load_balancing_scheme = "EXTERNAL"
  session_affinity      = "NONE"
  health_checks         = [google_compute_region_health_check.app.id]
  dynamic "backend" {
    for_each = google_compute_instance_group.web
    content {
      group          = backend.value.self_link
      balancing_mode = "CONNECTION"
    }
  }
}
resource "google_compute_forwarding_rule" "web" {
  region                = var.region
  name                  = "hw10-forward"
  load_balancing_scheme = "EXTERNAL"
  ip_protocol           = "TCP"
  ip_address            = google_compute_address.lb.address
  ports                 = ["8080"]
  backend_service       = google_compute_region_backend_service.web.id
}
output "lb_ip" { value = google_compute_address.lb.address }
output "sql_name" { value = google_sql_database_instance.db.name }
output "code_bucket" { value = google_storage_bucket.code.name }
