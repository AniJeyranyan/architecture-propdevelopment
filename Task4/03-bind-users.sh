#!/usr/bin/env bash
# Task 4, step 5: bind users to roles.
#
# Bindings target groups, not individual users. A user's groups come from the
# O= fields of their certificate (01-create-users.sh), so moving a person to
# another team means reissuing their certificate, not editing bindings.
#
#   cluster scope (ClusterRoleBinding)  -> viewer, operator, security, break-glass
#   namespace scope (RoleBinding)       -> domain teams in their own namespaces

set -euo pipefail

# ------------------------------------------------------------ cluster scope
kubectl apply -f - <<'EOF'
apiVersion: rbac.authorization.k8s.io/v1
kind: ClusterRoleBinding
metadata:
  name: propdev-viewers
roleRef: { apiGroup: rbac.authorization.k8s.io, kind: ClusterRole, name: propdev-cluster-viewer }
subjects:
  - { apiGroup: rbac.authorization.k8s.io, kind: Group, name: propdev-viewers }
  # the security team also sees the whole cluster read-only
  - { apiGroup: rbac.authorization.k8s.io, kind: Group, name: propdev-security }
---
apiVersion: rbac.authorization.k8s.io/v1
kind: ClusterRoleBinding
metadata:
  name: propdev-platform-engineers
roleRef: { apiGroup: rbac.authorization.k8s.io, kind: ClusterRole, name: propdev-cluster-operator }
subjects:
  - { apiGroup: rbac.authorization.k8s.io, kind: Group, name: propdev-platform-engineers }
---
apiVersion: rbac.authorization.k8s.io/v1
kind: ClusterRoleBinding
metadata:
  name: propdev-security
roleRef: { apiGroup: rbac.authorization.k8s.io, kind: ClusterRole, name: propdev-security-admin }
subjects:
  - { apiGroup: rbac.authorization.k8s.io, kind: Group, name: propdev-security }
---
# Break-glass: full cluster-admin. The group has no permanent members; a
# certificate with O=propdev-break-glass is issued for a few hours during an
# incident, with approval from the security team and the IT director.
apiVersion: rbac.authorization.k8s.io/v1
kind: ClusterRoleBinding
metadata:
  name: propdev-break-glass
roleRef: { apiGroup: rbac.authorization.k8s.io, kind: ClusterRole, name: cluster-admin }
subjects:
  - { apiGroup: rbac.authorization.k8s.io, kind: Group, name: propdev-break-glass }
EOF

# ---------------------------------------------------------- namespace scope
# namespace | team group (developer role) | leads group (secrets manager), "-" if none
DOMAINS=(
  "sales|propdev-team-sales|propdev-sales-leads"
  "housing|propdev-team-housing|propdev-housing-leads"
  "smart-home|propdev-team-smart-home|propdev-housing-leads"
  "finance|propdev-team-finance|propdev-finance-leads"
  "data|propdev-team-data|propdev-data-leads"
  "platform|-|-"   # shared Keycloak, Kafka, Vault, API gateway: operators + security only
)

for entry in "${DOMAINS[@]}"; do
  IFS='|' read -r ns team leads <<< "$entry"

  if [ "$team" != "-" ]; then
    kubectl apply -f - <<EOF
apiVersion: rbac.authorization.k8s.io/v1
kind: RoleBinding
metadata:
  name: $team-developer
  namespace: $ns
roleRef: { apiGroup: rbac.authorization.k8s.io, kind: ClusterRole, name: propdev-domain-developer }
subjects:
  - { apiGroup: rbac.authorization.k8s.io, kind: Group, name: $team }
EOF
  fi

  if [ "$leads" != "-" ]; then
    kubectl apply -f - <<EOF
apiVersion: rbac.authorization.k8s.io/v1
kind: RoleBinding
metadata:
  name: $leads-secrets
  namespace: $ns
roleRef: { apiGroup: rbac.authorization.k8s.io, kind: ClusterRole, name: propdev-domain-secrets-manager }
subjects:
  - { apiGroup: rbac.authorization.k8s.io, kind: Group, name: $leads }
EOF
  fi
done

echo
kubectl get clusterrolebindings -o wide | grep -E '^NAME|propdev-'
kubectl get rolebindings -A -o wide | grep -E '^NAMESPACE|propdev-'
