#!/usr/bin/env bash
# Task 4, step 4: create roles.
#
# 1. Namespaces that follow the company's organizational structure (one per
#    business domain plus a shared platform namespace).
# 2. Cluster-wide roles: viewer, operator (configures the cluster),
#    security admin (privileged). Break-glass uses the built-in cluster-admin.
# 3. Domain roles, defined once as ClusterRoles and granted per namespace
#    with RoleBindings in 03-bind-users.sh, so they never apply cluster-wide.
#
# Kubernetes RBAC is allow-only, so every role lists exactly what it may do.
# Nothing below grants access to Secrets except the two privileged roles.
# Every domain namespace enforces the Pod Security "baseline" profile, so a
# team cannot use a privileged or hostPath pod to break out to the node.

set -euo pipefail

kubectl apply -f - <<'EOF'
# ---------------------------------------------------------------- namespaces
apiVersion: v1
kind: Namespace
metadata:
  name: sales
  labels:
    propdev.ru/domain: sales
    propdev.ru/owner: sales-it
    pod-security.kubernetes.io/enforce: baseline     # no privileged, hostPath, hostNetwork pods
    pod-security.kubernetes.io/warn: restricted
    pod-security.kubernetes.io/audit: restricted
---
apiVersion: v1
kind: Namespace
metadata:
  name: housing
  labels:
    propdev.ru/domain: housing
    propdev.ru/owner: housing-it
    pod-security.kubernetes.io/enforce: baseline     # no privileged, hostPath, hostNetwork pods
    pod-security.kubernetes.io/warn: restricted
    pod-security.kubernetes.io/audit: restricted
---
apiVersion: v1
kind: Namespace
metadata:
  name: smart-home
  labels:
    propdev.ru/domain: smart-home
    propdev.ru/owner: housing-it
    pod-security.kubernetes.io/enforce: baseline     # no privileged, hostPath, hostNetwork pods
    pod-security.kubernetes.io/warn: restricted
    pod-security.kubernetes.io/audit: restricted
---
apiVersion: v1
kind: Namespace
metadata:
  name: finance
  labels:
    propdev.ru/domain: finance
    propdev.ru/owner: finance-it
    pod-security.kubernetes.io/enforce: baseline     # no privileged, hostPath, hostNetwork pods
    pod-security.kubernetes.io/warn: restricted
    pod-security.kubernetes.io/audit: restricted
---
apiVersion: v1
kind: Namespace
metadata:
  name: data
  labels:
    propdev.ru/domain: data
    propdev.ru/owner: data-team
    pod-security.kubernetes.io/enforce: baseline     # no privileged, hostPath, hostNetwork pods
    pod-security.kubernetes.io/warn: restricted
    pod-security.kubernetes.io/audit: restricted
---
apiVersion: v1
kind: Namespace
metadata:
  name: platform
  labels:
    propdev.ru/domain: platform
    propdev.ru/owner: platform-team
    pod-security.kubernetes.io/enforce: baseline     # no privileged, hostPath, hostNetwork pods
    pod-security.kubernetes.io/warn: restricted
    pod-security.kubernetes.io/audit: restricted
---
# ------------------------------------------------------- 1. read-only viewer
apiVersion: rbac.authorization.k8s.io/v1
kind: ClusterRole
metadata:
  name: propdev-cluster-viewer
  labels: { propdev.ru/role-type: read-only }
rules:
  - apiGroups: [""]
    resources: [pods, pods/log, services, endpoints, configmaps, events, namespaces, nodes,
                persistentvolumes, persistentvolumeclaims, serviceaccounts,
                resourcequotas, limitranges, replicationcontrollers]
    verbs: [get, list, watch]
  - apiGroups: [apps, batch, autoscaling, policy, networking.k8s.io, discovery.k8s.io,
                storage.k8s.io, scheduling.k8s.io, node.k8s.io, apiextensions.k8s.io,
                admissionregistration.k8s.io, metrics.k8s.io]
    resources: ["*"]
    verbs: [get, list, watch]
  - apiGroups: [rbac.authorization.k8s.io]
    resources: [roles, rolebindings, clusterroles, clusterrolebindings]
    verbs: [get, list, watch]
  # no secrets, no pods/exec, pods/portforward, nodes/proxy, no write verbs
---
# ---------------------------------------- 2. operator: configures the cluster
apiVersion: rbac.authorization.k8s.io/v1
kind: ClusterRole
metadata:
  name: propdev-cluster-operator
  labels: { propdev.ru/role-type: configure }
rules:
  - apiGroups: [""]
    resources: [namespaces, nodes, persistentvolumes, persistentvolumeclaims, resourcequotas,
                limitranges, services, endpoints, configmaps, pods, pods/log, pods/eviction,
                serviceaccounts, events, replicationcontrollers]
    verbs: [get, list, watch, create, update, patch, delete]
  - apiGroups: [apps, batch, autoscaling, policy, networking.k8s.io, discovery.k8s.io,
                storage.k8s.io, scheduling.k8s.io, node.k8s.io, apiextensions.k8s.io,
                coordination.k8s.io]
    resources: ["*"]
    verbs: [get, list, watch, create, update, patch, delete]
  - apiGroups: [metrics.k8s.io]
    resources: ["*"]
    verbs: [get, list, watch]
  # admission webhooks see every request (including Secret bodies) and can
  # switch off policy, so they are owned by security; operators only read them
  - apiGroups: [admissionregistration.k8s.io]
    resources: ["*"]
    verbs: [get, list, watch]
  # RBAC is visible but not editable: operators cannot grant themselves more rights
  - apiGroups: [rbac.authorization.k8s.io]
    resources: [roles, rolebindings, clusterroles, clusterrolebindings]
    verbs: [get, list, watch]
  # no secrets, no pods/exec, no serviceaccounts/token, no impersonate, no CSR approval
---
# ------------------------------------- 3. security admin: privileged actions
apiVersion: rbac.authorization.k8s.io/v1
kind: ClusterRole
metadata:
  name: propdev-security-admin
  labels: { propdev.ru/role-type: privileged }
rules:
  - apiGroups: [""]
    resources: [secrets]
    verbs: [get, list, watch, create, update, patch, delete]
  # manages access: roles, bindings (bind/escalate let it grant roles it holds or not)
  - apiGroups: [rbac.authorization.k8s.io]
    resources: [roles, rolebindings, clusterroles, clusterrolebindings]
    verbs: [get, list, watch, create, update, patch, delete, bind, escalate]
  # user onboarding: approves client certificate requests
  - apiGroups: [certificates.k8s.io]
    resources: [certificatesigningrequests]
    verbs: [get, list, watch, create, delete]
  - apiGroups: [certificates.k8s.io]
    resources: [certificatesigningrequests/approval]
    verbs: [update]
  - apiGroups: [certificates.k8s.io]
    resources: [signers]
    resourceNames: [kubernetes.io/kube-apiserver-client]
    verbs: [approve]
  # admission control (Pod Security / Kyverno / Gatekeeper webhooks) is a security control
  - apiGroups: [admissionregistration.k8s.io]
    resources: ["*"]
    verbs: [get, list, watch, create, update, patch, delete]
  # network isolation between domains is a security control
  - apiGroups: [networking.k8s.io]
    resources: [networkpolicies]
    verbs: [get, list, watch, create, update, patch, delete]
  # workloads and the rest of the cluster: read-only (via propdev-cluster-viewer binding)
---
# --------------------------------- 4. domain developer (granted per namespace)
apiVersion: rbac.authorization.k8s.io/v1
kind: ClusterRole
metadata:
  name: propdev-domain-developer
  labels: { propdev.ru/role-type: namespace }
rules:
  - apiGroups: [""]
    resources: [pods, services, endpoints, configmaps, persistentvolumeclaims]
    verbs: [get, list, watch, create, update, patch, delete]
  - apiGroups: [""]
    resources: [pods/log, events, serviceaccounts, resourcequotas, limitranges]
    verbs: [get, list, watch]
  - apiGroups: [apps]
    resources: [deployments, deployments/scale, statefulsets, statefulsets/scale,
                replicasets, daemonsets]
    verbs: [get, list, watch, create, update, patch, delete]
  - apiGroups: [batch]
    resources: [jobs, cronjobs]
    verbs: [get, list, watch, create, update, patch, delete]
  - apiGroups: [autoscaling]
    resources: [horizontalpodautoscalers]
    verbs: [get, list, watch, create, update, patch, delete]
  - apiGroups: [networking.k8s.io]
    resources: [ingresses]
    verbs: [get, list, watch, create, update, patch, delete]
  - apiGroups: [networking.k8s.io]
    resources: [networkpolicies]
    verbs: [get, list, watch]
  - apiGroups: [policy]
    resources: [poddisruptionbudgets]
    verbs: [get, list, watch, create, update, patch, delete]
  # no secrets (applications get them from Vault), no pods/exec, no RBAC changes
---
# ------------- 5. domain secrets manager: privileged, own namespace only (leads)
apiVersion: rbac.authorization.k8s.io/v1
kind: ClusterRole
metadata:
  name: propdev-domain-secrets-manager
  labels: { propdev.ru/role-type: privileged }
rules:
  - apiGroups: [""]
    resources: [secrets]
    verbs: [get, list, watch, create, update, patch, delete]
  - apiGroups: [""]
    resources: [pods/exec]
    verbs: [create]
EOF

echo
echo "Roles created:"
kubectl get clusterroles -l 'propdev.ru/role-type' -L propdev.ru/role-type
