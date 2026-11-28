# Task 4. Protecting access to the Kubernetes cluster

## Deliverables

| File | Step | What it does |
| ---- | ---- | ------------ |
| [01-create-users.sh](01-create-users.sh) | 3 | Creates 7 users with client certificates signed by the cluster CA (CSR API). CN = user name, O = groups. Adds a kubectl context for each user. |
| [02-create-roles.sh](02-create-roles.sh) | 4 | Creates the domain namespaces and the 5 PropDevelopment roles from the table below. |
| [03-bind-users.sh](03-bind-users.sh) | 5 | Binds the groups to the roles: cluster-wide for platform roles, per namespace for domain teams. Includes the break-glass binding. |

## Design decisions

The decisions follow from Tasks 1–3:

- **Namespaces follow the organizational structure.** The domains come from the case (Task 2, section 1): `sales`, `housing`, `finance`, `data`, plus `smart-home` for the new partner integration from Task 3 and `platform` for shared services (Keycloak, Kafka, Vault, API gateway). A team gets rights only in its own namespace, through a RoleBinding to a shared ClusterRole. A finance developer can't touch `sales`, and nobody outside the platform and security groups can touch `platform`.
- **Bindings target groups, not people.** Groups come from the certificate's `O=` fields. In production the same groups come from Active Directory via Keycloak OIDC, which matches the "merge AD, automatic deprovisioning tied to HR" recommendation from Task 2. Then a person who changes teams or leaves loses access without anyone editing RBAC.
- **Secrets are a privileged action.** Only `propdev-security-admin` (cluster-wide) and `propdev-domain-secrets-manager` (team leads, own namespace only) can read secrets. Applications get secrets from Vault (Task 3). Developers and operators have no secret access and no `pods/exec`, which would let them read a container's mounted secrets.
- **Separation of duties.** Operators configure the cluster but can't change RBAC, so they can't grant themselves more rights. The security team manages RBAC and approves user certificates but doesn't deploy workloads. Full `cluster-admin` is break-glass only.
- **No escape to the node.** Every domain namespace enforces the Pod Security `baseline` profile (warn and audit on `restricted`). A developer can’t run a privileged, hostPath or hostNetwork pod to get around RBAC. Admission webhooks see every request, including Secret bodies, and can switch policy off, so only security can change them.
- **Short-lived credentials.** User certificates are issued for 30 days. Kubernetes can't revoke a client certificate, so short lifetimes limit the damage from a leaked key.

## Roles

| Role | Permissions | User groups |
| ---- | ----------- | ----------- |
| `propdev-cluster-viewer` (ClusterRole, bound cluster-wide) | **Read-only.** `get`, `list`, `watch` on workloads, pods and logs, services, configmaps, namespaces, nodes, storage, network, autoscaling, CRDs, admission webhooks and RBAC objects in all namespaces. **No** secrets, `exec`, `port-forward`, `proxy` or write verbs. | `propdev-viewers`: support, auditors, architects, IT management. Also `propdev-security`. |
| `propdev-cluster-operator` (ClusterRole, bound cluster-wide) | **Configures the cluster.** Full CRUD on namespaces, nodes (cordon/drain), PVs and StorageClasses, quotas and limit ranges, workloads in all namespaces, services, ingress, network policies, CRDs, priority classes and leases. RBAC and admission webhooks are **read-only**. **No** secrets, `exec`, service account tokens, impersonation or CSR approval. | `propdev-platform-engineers`: DevOps / platform team. |
| `propdev-security-admin` (ClusterRole, bound cluster-wide) | **Privileged.** Full access to **secrets** in all namespaces. Manages RBAC (roles, bindings, with `bind` and `escalate`). Approves user certificate requests (CSR API, `kube-apiserver-client` signer). Manages admission webhooks (Pod Security, Kyverno / Gatekeeper) and network policies. Can’t deploy workloads; everything else is read-only through the viewer role. | `propdev-security`: information security specialists. |
| `propdev-domain-developer` (ClusterRole, bound per namespace) | **Develops and runs the team's services in its own namespace.** CRUD on deployments, statefulsets, jobs and cronjobs, pods, services, configmaps, PVCs, ingresses, HPAs and PDBs. Read-only on logs, events, service accounts, quotas and network policies. **No** secrets, `exec` or RBAC. | `propdev-team-sales` → `sales`; `propdev-team-housing` → `housing`; `propdev-team-smart-home` → `smart-home`; `propdev-team-finance` → `finance`; `propdev-team-data` → `data`. |
| `propdev-domain-secrets-manager` (ClusterRole, bound per namespace) | **Privileged, own namespace only.** Full access to **secrets** and `pods/exec` for incident debugging in the team's namespace. Granted on top of the developer role. | `propdev-sales-leads` → `sales`; `propdev-housing-leads` → `housing`, `smart-home`; `propdev-finance-leads` → `finance`; `propdev-data-leads` → `data`. |
| `cluster-admin` (built-in, bound cluster-wide) | **Break-glass.** Unrestricted access to everything. | `propdev-break-glass`: no permanent members. A certificate with this group is issued for a few hours during an incident, with approval from security and the IT director, and its use is reviewed afterwards. |

### Users created by the script

| User | Groups | Effective access |
| ---- | ------ | ---------------- |
| `olga.ivanova` | `propdev-viewers` | Reads the whole cluster, no secrets |
| `dmitry.smirnov` | `propdev-platform-engineers` | Configures the cluster, no secrets, no RBAC changes |
| `elena.kuznetsova` | `propdev-security` | Secrets, RBAC and CSR approval, read-only otherwise |
| `sergey.popov` | `propdev-team-sales` | Deploys in `sales` only |
| `anna.sokolova` | `propdev-team-housing`, `propdev-team-smart-home` | Deploys in `housing` and `smart-home` |
| `pavel.morozov` | `propdev-team-finance`, `propdev-finance-leads` | Deploys in `finance`, manages its secrets |
| `maria.volkova` | `propdev-team-data` | Deploys in `data` only |

## How to run

Requirements: `minikube`, `kubectl`, `openssl` and bash (Git Bash on Windows).

```bash
minikube start -p propdev-rbac          # empty cluster
./02-create-roles.sh                    # namespaces + roles
./03-bind-users.sh                      # group -> role bindings
./01-create-users.sh                    # users + kubectl contexts
```

The scripts are idempotent and can run in any order. Bindings to groups are valid before any user exists. Keys and certificates go to `users/`, which is git-ignored and must never be committed.

## Verification

I ran the scripts on an empty Minikube (`minikube v1.39.0`, Kubernetes `v1.37.0`, profile `propdev-rbac`). Each check uses the user's own certificate context (`kubectl --context=<user> ...`), not `--as` impersonation. That way certificate issuance, group mapping and the bindings are all tested together.

| User | Command | Result |
| ---- | ------- | ------ |
| olga.ivanova (viewer) | `get pods -A` | allowed |
| olga.ivanova | `get secrets -n finance` | **denied** |
| olga.ivanova | `create namespace test-x` | **denied** |
| dmitry.smirnov (operator) | `create namespace ops-test` | allowed |
| dmitry.smirnov | `get secrets -n finance` | **denied** |
| dmitry.smirnov | `create clusterrolebinding ... --clusterrole=cluster-admin` (self-escalation) | **denied** |
| elena.kuznetsova (security) | `get secrets -n finance` | allowed |
| elena.kuznetsova | `create deployment -n sales` | **denied** |
| sergey.popov (sales dev) | `create deployment -n sales` | allowed |
| sergey.popov | `get pods -n finance` | **denied** |
| sergey.popov | `get secrets -n sales` | **denied** |
| anna.sokolova (housing + smart home) | `get pods -n smart-home` | allowed |
| anna.sokolova | `get pods -n sales` | **denied** |
| pavel.morozov (finance lead) | `get secrets -n finance` | allowed |
| pavel.morozov | `get secrets -n sales` | **denied** |
| maria.volkova (data) | `get pods -n data` | allowed |
| maria.volkova | `get pods -n platform` | **denied** |
| sergey.popov | `create` a pod with `privileged: true` in `sales` | **denied** by Pod Security `baseline` |
| sergey.popov | `run web --image=nginx -n sales` | allowed |
| dmitry.smirnov | `create` a ValidatingWebhookConfiguration | **denied** |
| elena.kuznetsova | `create` a ValidatingWebhookConfiguration | allowed |
| olga.ivanova | `get validatingwebhookconfigurations` | allowed |

`kubectl --context=sergey.popov auth whoami` shows `Username sergey.popov, Groups [propdev-team-sales system:authenticated]`. That confirms the groups come from the certificate's `O=` fields.

## Limitations and next steps

- **Certificates are for the demo.** In production, users sign in through Keycloak OIDC (`--oidc-issuer-url`, `groups` claim from AD), as in Tasks 2 and 3. Group membership then follows HR changes automatically, and access can be revoked at once, which isn't possible with client certificates.
- **RBAC alone doesn't stop secret exposure through workloads.** Anyone who can create a pod in a namespace can mount that namespace's secrets into it. This is mitigated by keeping application secrets in Vault rather than Kubernetes Secrets, and by Pod Security Admission and admission policies (Kyverno / OPA Gatekeeper).
- **The privileged roles are high-trust by nature.**
  - `propdev-security-admin` has `bind`, `escalate` and CSR approval, so it could bind `cluster-admin` to itself or approve a certificate with `O=propdev-break-glass`.
  - `propdev-cluster-operator` can create pods in `kube-system`, which has no Pod Security enforcement. It can also relabel a namespace to drop its Pod Security labels.
  - RBAC can’t close these gaps. They are covered by four-eyes approval (security together with the IT director) for break-glass, by SIEM alerts on bindings to `cluster-admin` and CSRs for privileged groups, and by a Kyverno policy that protects namespace labels and `kube-system`.
- Enable the API server **audit log** for secrets, RBAC changes, `exec` and break-glass use, and send it to the SIEM. Review privileged group membership quarterly (Task 2 recommendation).
