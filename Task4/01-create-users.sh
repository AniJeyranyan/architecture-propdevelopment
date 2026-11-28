#!/usr/bin/env bash
# Task 4, step 3: create cluster users.
#
# Kubernetes has no "user" objects. A user is anyone who presents a client
# certificate signed by the cluster CA: CN = user name, O = groups.
# For each user this script:
#   1. generates a private key and a CSR (CN=<user>, O=<group>...);
#   2. submits it to the cluster as a CertificateSigningRequest;
#   3. approves it (in production the security team approves CSRs, see the
#      propdev-security-admin role) and downloads the signed certificate;
#   4. adds the user's credentials and a kubectl context to the kubeconfig.
#
# Keys and certificates are written to ./users/<name>/ (git-ignored).
# Usage: ./01-create-users.sh [kubeconfig-cluster-name]   (default: current context's cluster)

set -euo pipefail
export MSYS2_ARG_CONV_EXCL="/CN"   # Git Bash on Windows: do not rewrite "/CN=..." into a file path

CLUSTER="${1:-$(kubectl config view --minify -o jsonpath='{.clusters[0].name}')}"
OUT_DIR="$(cd "$(dirname "$0")" && pwd)/users"
CERT_TTL_SECONDS=$((30 * 24 * 3600))   # short-lived certificates: 30 days, then reissue

# user name | groups (comma-separated). Groups map to roles in 03-bind-users.sh.
USERS=(
  "olga.ivanova|propdev-viewers"                              # support / auditor: read-only
  "dmitry.smirnov|propdev-platform-engineers"                 # DevOps: configures the cluster
  "elena.kuznetsova|propdev-security"                         # security specialist: privileged
  "sergey.popov|propdev-team-sales"                           # Sales domain developer
  "anna.sokolova|propdev-team-housing,propdev-team-smart-home" # Housing + smart home developer
  "pavel.morozov|propdev-team-finance,propdev-finance-leads"  # Finance team lead
  "maria.volkova|propdev-team-data"                           # Data (DWH / BI) engineer
)

mkdir -p "$OUT_DIR"

for entry in "${USERS[@]}"; do
  user="${entry%%|*}"
  groups="${entry#*|}"
  dir="$OUT_DIR/$user"
  mkdir -p "$dir"

  subject="/CN=$user"
  IFS=',' read -ra group_list <<< "$groups"
  for g in "${group_list[@]}"; do subject+="/O=$g"; done

  echo ">>> $user  ($groups)"

  # 1. key + CSR
  openssl genrsa -out "$dir/$user.key" 2048
  openssl req -new -key "$dir/$user.key" -subj "$subject" -out "$dir/$user.csr"

  # 2. submit the CSR (recreate it if the script is re-run)
  kubectl delete csr "$user" --ignore-not-found >/dev/null
  cat <<EOF | kubectl apply -f -
apiVersion: certificates.k8s.io/v1
kind: CertificateSigningRequest
metadata:
  name: $user
  labels:
    propdev.ru/purpose: user-onboarding
spec:
  request: $(base64 < "$dir/$user.csr" | tr -d '\n')
  signerName: kubernetes.io/kube-apiserver-client
  expirationSeconds: $CERT_TTL_SECONDS
  usages:
    - client auth
EOF

  # 3. approve and fetch the signed certificate
  kubectl certificate approve "$user" >/dev/null
  for _ in $(seq 1 20); do
    cert="$(kubectl get csr "$user" -o jsonpath='{.status.certificate}')"
    [ -n "$cert" ] && break
    sleep 1
  done
  [ -n "$cert" ] || { echo "certificate for $user was not issued" >&2; exit 1; }
  echo "$cert" | base64 -d > "$dir/$user.crt"

  # 4. kubeconfig entries
  kubectl config set-credentials "$user" \
    --client-key="$dir/$user.key" --client-certificate="$dir/$user.crt" --embed-certs=true >/dev/null
  kubectl config set-context "$user" --cluster="$CLUSTER" --user="$user" >/dev/null
  echo "    context '$user' added (cluster: $CLUSTER)"
done

echo
echo "Users created. Example: kubectl --context olga.ivanova get pods -A"
