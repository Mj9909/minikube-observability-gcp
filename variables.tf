variable "project_id" {
  description = "GCP project ID"
  type        = string
  default     = "your-project-id"  # Replace with your GCP project ID
}

variable "region" {
  description = "GCP region"
  type        = string
  default     = "us-central1"
}

variable "instance_type" {
  description = "GCE machine type (free-tier eligible)"
  type        = string
  default     = "e2-micro"
}

variable "project_name" {
  description = "Name prefix for all resources"
  type        = string
  default     = "minikube-obs"
}