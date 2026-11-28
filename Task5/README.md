# Task 5. Managing traffic inside the Kubernetes cluster

## Deliverables

| File | Contents |
| ---- | -------- |
| [non-admin-api-allow.yaml](non-admin-api-allow.yaml) | All five network policies in one file: `default-deny-ingress`, which isolates every pod, plus the allow rules for both pairs. It is applied with the single command from the assignment, `kubectl apply -f non-admin-api-allow.yaml`. |
| [deploy-services.sh](deploy-services.sh) | Deploys the four nginx services with role labels (skipping any that already exist) and applies the policy file. |

## Services

All four run in one namespace (`default`) and are created with the command from the assignment:

```bash
kubectl run front-end-app          --image=nginx --labels role=front-end          --expose --port 80
kubectl run back-end-api-app       --image=nginx --labels role=back-end-api       --expose --port 80
kubectl run admin-front-end-app    --image=nginx --labels role=admin-front-end    --expose --port 80
kubectl run admin-back-end-api-app --image=nginx --labels role=admin-back-end-api --expose --port 80
```

The `role` label works as the service's role, and the policies select pods only by that label.

## How the policies work

By default a Kubernetes pod accepts traffic from any pod. `default-deny-ingress` selects every pod (`podSelector: {}`) and allows no ingress, so every service is isolated. Each allow policy then opens one direction for one pair on TCP 80:

| Policy | Applies to (`role`) | Allows traffic from (`role`) |
| ------ | ------------------- | ---------------------------- |
| `back-end-api-allow-from-front-end` | `back-end-api` | `front-end` |
| `front-end-allow-from-back-end-api` | `front-end` | `back-end-api` |
| `admin-back-end-api-allow-from-admin-front-end` | `admin-back-end-api` | `admin-front-end` |
| `admin-front-end-allow-from-admin-back-end-api` | `admin-front-end` | `admin-back-end-api` |

Network policies are additive. A pod accepts a connection if any policy that selects it allows that connection, so the deny-all and allow policies combine without conflict. Reply packets on an allowed connection always get through, so each pair of policies gives traffic in both directions.

The policies control ingress only. Each service is protected on its receiving side, and DNS keeps working without extra egress rules. This matches the requirement to isolate traffic *to* the services.

## How to run

Network policies are enforced only by a CNI plugin that supports them. Minikube's default plugin doesn't, so start the cluster with Calico:

```bash
minikube start --cni=calico
./deploy-services.sh
```

Or run the four `kubectl run` commands above and apply the policies by hand:

```bash
kubectl apply -f non-admin-api-allow.yaml
```

All the policies are in one file on purpose. If the deny-all and admin rules sat in separate files, applying only `non-admin-api-allow.yaml` (the command in the assignment) would leave `admin-front-end` and `admin-back-end-api` open to every pod. I checked this on the cluster before merging the files.

## Verification

I ran this from a clean namespace on an empty Minikube (`v1.39.0`, Kubernetes `v1.37.0`, Calico CNI). Each service pod called the others with `kubectl exec <src>-app -- curl -m 2 http://<dst>-app`:

| From \ To | front-end-app | back-end-api-app | admin-front-end-app | admin-back-end-api-app |
| --------- | ------------- | ---------------- | ------------------- | ---------------------- |
| **front-end** | — | ✅ allowed | ❌ blocked | ❌ blocked |
| **back-end-api** | ✅ allowed | — | ❌ blocked | ❌ blocked |
| **admin-front-end** | ❌ blocked | ❌ blocked | — | ✅ allowed |
| **admin-back-end-api** | ❌ blocked | ❌ blocked | ✅ allowed | — |

Blocked calls end with curl exit code 28 (timeout). The packets are dropped by the policy; this isn't a DNS or service error.

I also used the test pod from the assignment:

```bash
kubectl run test-$RANDOM --rm -i -t --image=alpine -- sh
/ # wget -qO- --timeout=2 http://back-end-api-app
```

| Test pod | Target | Result |
| -------- | ------ | ------ |
| no label | any of the four services | ❌ blocked (timeout) |
| `--labels role=front-end` | `back-end-api-app` | ✅ allowed (nginx welcome page) |
| `--labels role=front-end` | `front-end-app`, `admin-front-end-app`, `admin-back-end-api-app` | ❌ blocked |
| `--labels role=admin-front-end` | `admin-back-end-api-app` | ✅ allowed |
| `--labels role=admin-front-end` | `front-end-app`, `back-end-api-app`, `admin-front-end-app` | ❌ blocked |

A pod without a role can't reach any service. A pod with the `front-end` role reaches the regular API but not the admin API.
