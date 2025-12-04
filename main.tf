provider "google" {
  project = var.project_id
  region  = var.region
}

# VPC (auto mode for simplicity - handles subnets, routes, IGW)
resource "google_compute_network" "main" {
  name                    = "${var.project_name}-vpc"
  auto_create_subnetworks = true
  mtu                     = 1460
}

# Subnet (first auto-created one)
data "google_compute_subnetwork" "public" {
  name   = google_compute_network.main.auto_create_subnetworks_range_name
  region = var.region
  network = google_compute_network.main.id
}

# Firewall (allow SSH + NodePorts)
resource "google_compute_firewall" "allow_ports" {
  name    = "${var.project_name}-firewall"
  network = google_compute_network.main.name

  allow {
    protocol = "tcp"
    ports    = ["22", "30000", "30001", "30080"]
  }

  source_ranges = ["0.0.0.0/0"]
  target_tags   = ["minikube-host"]
}

# IAM Service Account for Cloud Logging
resource "google_service_account" "vm_sa" {
  account_id   = "${var.project_name}-sa"
  display_name = "Minikube VM Service Account"
}

resource "google_project_iam_member" "logging_writer" {
  project = var.project_id
  role    = "roles/logging.logWriter"
  member  = "serviceAccount:${google_service_account.vm_sa.email}"
}

# Latest Debian 12 Image
data "google_compute_image" "debian_12" {
  family  = "debian-12"
  project = "debian-cloud"
}

# SSH Key Pair
resource "tls_private_key" "gce_key" {
  algorithm = "ED25519"
}

resource "local_file" "private_key" {
  content         = tls_private_key.gce_key.private_key_openssh
  filename        = "gce_key.pem"
  file_permission = "0600"
}

# GCE Instance
resource "google_compute_instance" "minikube" {
  name         = "${var.project_name}-minikube-host"
  machine_type = var.instance_type
  zone         = "${var.region}-a"

  tags = ["minikube-host"]

  boot_disk {
    initialize_params {
      image = data.google_compute_image.debian_12.self_link
      size  = 20
      type  = "pd-standard"
    }
  }

  network_interface {
    network = google_compute_network.main.id
    subnetwork = data.google_compute_subnetwork.public.id
    access_config {
      // Ephemeral public IP
    }
  }

  metadata = {
    ssh-keys = "ec2-user:${tls_private_key.gce_key.public_key_openssh}"
    startup-script = templatefile("${path.module}/startup.sh.tpl", {
      project_name = var.project_name
      project_id   = var.project_id
      region       = var.region
    })
  }

  service_account {
    email  = google_service_account.vm_sa.email
    scopes = ["logging.write", "cloud-platform"]
  }

  scheduling {
    preemptible = false
    on_host_maintenance = "MIGRATE"
  }

  labels = {
    name = "${var.project_name}-minikube-host"
  }
}