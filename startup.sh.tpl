#!/bin/bash
set -euo pipefail

# Variables from Terraform
PROJECT_NAME="${project_name}"
PROJECT_ID="${project_id}"
REGION="${region}"
LOG_BUCKET="_Default"  # Use default log bucket in Cloud Logging

# Update system
apt-get update -y && apt-get upgrade -y
apt-get install -y apt-transport-https ca-certificates curl gnupg lsb-release jq tar git conntrack

# Install Docker
curl -fsSL https://download.docker.com/linux/debian/gpg | gpg --dearmor -o /usr/share/keyrings/docker-archive-keyring.gpg
echo "deb [arch=$(dpkg --print-architecture) signed-by=/usr/share/keyrings/docker-archive-keyring.gpg] https://download.docker.com/linux/debian $(lsb_release -cs) stable" | tee /etc/apt/sources.list.d/docker.list > /dev/null
apt-get update
apt-get install -y docker-ce docker-ce-cli containerd.io
usermod -aG docker ec2-user  # Note: User is 'ec2-user' but Debian uses root; adjust if needed
systemctl enable docker
systemctl start docker

# Install kubectl
curl -LO "https://dl.k8s.io/release/$(curl -L -s https://dl.k8s.io/release/stable.txt)/bin/linux/amd64/kubectl"
install -o root -g root -m 0755 kubectl /usr/local/bin/kubectl

# Install Helm
curl -fsSL -o get_helm.sh https://raw.githubusercontent.com/helm/helm/main/scripts/get-helm-3
chmod 700 get_helm.sh
./get_helm.sh

# Install Minikube (x86_64 for e2-micro)
curl -LO https://storage.googleapis.com/minikube/releases/latest/minikube-linux-amd64
install minikube-linux-amd64 /usr/local/bin/minikube

# Start Minikube (lightweight for e2-micro)
su - ec2-user -c "minikube start --driver=docker --cpus=1 --memory=512mb --force"

# Wait for cluster
su - ec2-user -c "kubectl wait --for=condition=Ready nodes --all --timeout=300s"

# Install Fluent Bit (host-level for container logs to Cloud Logging)
curl https://raw.githubusercontent.com/fluent/fluent-bit/master/install.sh | sh
cat <<EOF > /etc/fluent-bit/fluent-bit.conf
[SERVICE]
    Flush         1
    Log_Level     info
    Daemon        off
    Parsers_File  parsers.conf
    HTTP_Server   On
    HTTP_Listen   0.0.0.0
    HTTP_Port     2020

[INPUT]
    Name              tail
    Path              /var/log/containers/*.log
    Parser            docker
    Tag               kube.*
    Mem_Buf_Limit     5MB
    Skip_Long_Lines   On

[OUTPUT]
    Name                stackdriver
    Match               *
    Project_Id          $PROJECT_ID
    Log_Name            projects/$PROJECT_ID/logs/$PROJECT_NAME
    Auto_Detect_Resource On
    Resource_type       gce_instance
    Label_Key           instance_id
    Resource_label      zone $REGION-a
    Resource_label      instance_id $(curl -s "http://metadata.google.internal/computeMetadata/v1/instance/id" -H "Metadata-Flavor: Google")
EOF

systemctl enable fluent-bit
systemctl start fluent-bit

# Add Helm repos (as ec2-user)
su - ec2-user -c "helm repo add prometheus-community https://prometheus-community.github.io/helm-charts"
su - ec2-user -c "helm repo update"

# Install kube-prometheus-stack (lightweight)
su - ec2-user -c "helm upgrade --install monitoring prometheus-community/kube-prometheus-stack \
  --namespace monitoring --create-namespace --wait \
  --set prometheus.prometheusSpec.resources.requests.memory=100Mi \
  --set grafana.resources.requests.memory=64Mi \
  --set grafana.service.type=NodePort \
  --set grafana.service.nodePort=30001 \
  --set prometheus.service.type=NodePort \
  --set prometheus.service.nodePort=30000"

# Deploy sample app
su - ec2-user -c "kubectl apply -f - <<EOF
apiVersion: v1
kind: Namespace
metadata:
  name: demo
---
apiVersion: apps/v1
kind: Deployment
metadata:
  name: metrics-demo
  namespace: demo
spec:
  replicas: 1
  selector:
    matchLabels:
      app: metrics-demo
  template:
    metadata:
      labels:
        app: metrics-demo
    spec:
      containers:
      - name: app
        image: paulbouwer/hello-kubernetes:1.10
        ports:
        - containerPort: 8080
        env:
        - name: PROMETHEUS_METRICS
          value: 'true'
---
apiVersion: v1
kind: Service
metadata:
  name: metrics-demo
  namespace: demo
  annotations:
    prometheus.io/scrape: 'true'
    prometheus.io/port:   '8080'
spec:
  selector:
    app: metrics-demo
  ports:
    - port: 8080
      targetPort: 8080
---
apiVersion: v1
kind: Service
metadata:
  name: metrics-demo-np
  namespace: demo
spec:
  type: NodePort
  selector:
    app: metrics-demo
  ports:
    - port: 8080
      nodePort: 30080
EOF"

echo "Bootstrap complete! Check logs: journalctl -u fluent-bit -f" > /var/log/bootstrap-complete.log