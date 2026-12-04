terraform {
  required_version = "= 1.12.2"
  required_providers {
    google = {
      source  = "hashicorp/google"
      version = "= 6.35.0"
    }
    random = {
      source  = "hashicorp/random"
      version = "= 3.7.2"
    }
  }
}
provider "google" {
  project = var.project
  region  = var.region
}
variable "project" { type = string }
variable "pages_bucket" { type = string }
variable "region" {
  type    = string
  default = "us-west1"
}
locals {
  zones = { a = "${var.region}-a", b = "${var.region}-b" }
}

variable "data_region" {
  type    = string
  default = "us-central1"
}
