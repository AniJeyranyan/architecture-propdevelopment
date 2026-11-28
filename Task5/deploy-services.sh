#!/usr/bin/env bash
# Deploys the four nginx services with role labels and applies the network policies.
# Run against a cluster whose CNI enforces NetworkPolicy, e.g.:
#   minikube start --cni=calico
set -euo pipefail
cd "$(dirname "$0")"

for role in front-end back-end-api admin-front-end admin-back-end-api; do
  if kubectl get pod "$role-app" >/dev/null 2>&1; then
    echo "$role-app already exists, skipping"
  else
    kubectl run "$role-app" --image=nginx --labels "role=$role" --expose --port 80
  fi
done
kubectl wait --for=condition=Ready pod -l 'role in (front-end,back-end-api,admin-front-end,admin-back-end-api)' --timeout=180s

kubectl apply -f non-admin-api-allow.yaml

kubectl get pods,svc --show-labels
kubectl get networkpolicy
