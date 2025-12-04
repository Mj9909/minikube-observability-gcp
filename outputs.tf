output "gce_external_ip" {
  value = google_compute_instance.minikube.network_interface[0].access_config[0].nat_ip
}

output "ssh_command" {
  value = "ssh -i gce_key.pem ec2-user@${google_compute_instance.minikube.network_interface[0].access_config[0].nat_ip} -o StrictHostKeyChecking=no"
}

output "cloud_logging_bucket" {
  value = "_Default (logs in projects/${var.project_id}/logs/${var.project_name})"
}

output "prometheus_url" {
  value = "http://${google_compute_instance.minikube.network_interface[0].access_config[0].nat_ip}:30000"
}

output "grafana_url" {
  value = "http://${google_compute_instance.minikube.network_interface[0].access_config[0].nat_ip}:30001"
}

output "sample_app_url" {
  value = "http://${google_compute_instance.minikube.network_interface[0].access_config[0].nat_ip}:30080"
}

output "bootstrap_time" {
  value = "Bootstrap takes ~8–10 minutes. SSH and check: journalctl -u fluent-bit -f"
}