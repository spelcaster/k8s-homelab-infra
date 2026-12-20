# infra

Kubernetes manifests for my homelab cluster, managed with [k3d](https://k3d.io) and [Kustomize](https://kustomize.io).

## Stack

- **Cluster**: single-server, single-agent [k3d](https://k3d.io) cluster, Traefik disabled
- **Ingress**: [Envoy Gateway](https://gateway.envoyproxy.io) via the Kubernetes Gateway API
- **TLS**: [cert-manager](https://cert-manager.io) with a self-signed homelab root CA, used to issue server certs (e.g. MySQL)
- **Data stores**: MySQL (StatefulSet, TLS-enabled) and Redis (StatefulSet, password-protected)
- **Bastion**: `socat`-proxy deployments that expose MySQL and Redis for local access without touching the services directly
- **Secrets**: created externally with `kubectl create secret`; no `secretGenerator` in the overlay. [OpenBAO](https://openbao.org) is planned to take over secret delivery via [External Secrets Operator](https://external-secrets.io); `overlays/local/eso-test` is a scratch overlay trying that out against an OpenBAO vault backend
- **GitOps**: migrating to [ArgoCD](https://argo-cd.readthedocs.io) for declarative delivery. ArgoCD itself is installed via `make argocd` (`bootstrap/argocd`); cert-manager, Envoy Gateway, External Secrets Operator and this repo's own overlay are defined as self-managed ArgoCD `Application` manifests in `cluster/applications`, not yet applied automatically by any `make` target

## Related repositories

- [services](https://github.com/spelcaster/k8s-homelab-services) - The apps that will be running on the homelab
- [ai](https://github.com/spelcaster/k8s-homelab-ai) - ai skills, subagents, etc used in common between service and infra repositories
- [openbao](https://github.com/spelcaster/k8s-homelab-openbao) - OpenBAO vault configuration, planned as the secret backend for External Secrets Operator

## Layout

```
cluster/
  k3d.yaml            k3d cluster definition
  applications/       ArgoCD Application manifests: cert-manager, envoy-gateway, external-secrets, infrastructure (this repo's overlays/local) — not yet applied by any `make` target
bootstrap/          cluster add-ons applied once, outside of app manifests
  argocd/             ArgoCD Helm values + install script (`make argocd`)
base/               Kustomize base, environment-agnostic resources
  gateway/            Gateway API GatewayClass/Gateway + namespace
  cert-manager/       self-signed ClusterIssuer, homelab root CA, CA ClusterIssuer
  mysql/              MySQL namespace, Service, StatefulSet, TLS cert + config
  redis/              Redis namespace, Service, StatefulSet
  bastion/            socat-proxy deployments for local DB/cache access
overlays/
  local/              local overlay composing mysql, redis, bastion, gateway, eso-test
    mysql/              mysql kustomization + mysql.env.example template
    redis/              redis kustomization + redis.env.example template
    eso-test/           scratch overlay: ExternalSecret/SecretStore testing OpenBAO vault integration
    coredns-custom.yaml CoreDNS patch for the `host.k3d.internal` k3d DNS issue (see Troubleshooting)
scripts/            one-off helper scripts, not wired into any `make` target
  s.py                converts a Kubernetes JWKS dump into PEM pubkeys for OpenBAO's JWT auth method
```

## Prerequisites

- [k3d](https://k3d.io)
- `kubectl`
- [cert-manager](https://cert-manager.io/docs/installation/) installed in the cluster (not included in this repo — install separately, e.g. via Helm, before applying `base/mysql`)

> **Known gap:** `cluster/applications` holds the ArgoCD `Application` manifests for cert-manager, Envoy Gateway, External Secrets Operator and this repo's own overlay, but nothing applies them to the cluster yet (no `make` target, no ArgoCD app-of-apps) — they still need `kubectl apply -f cluster/applications` by hand once ArgoCD is up via `make argocd`.

## Usage

```sh
# create the k3d cluster
make cluster

# install ArgoCD
make argocd

# apply the local overlay (namespaces, workloads)
make apply

# check gateway/controller status
make status
```

The overlay has no `secretGenerator` — secrets must exist in the cluster before the mysql/redis/bastion pods will start. For now they're created by hand (OpenBAO is planned to take this over); after `make apply` has created the namespaces, create the env files locally (git-ignored, see the `.env.example` templates under `overlays/local/mysql` and `overlays/local/redis`) and load them in:

```sh
# overlays/local/mysql/mysql.env
MYSQL_ROOT_PASSWORD=...
MYSQL_DATABASE=...
MYSQL_USER=...
MYSQL_PASSWORD=...
```

```sh
# overlays/local/redis/redis.env
REDIS_PASSWORD=...
```

```sh
kubectl create secret generic mysql-secret --namespace mysql --from-env-file=overlays/local/mysql/mysql.env
kubectl create secret generic redis-secret --namespace redis --from-env-file=overlays/local/redis/redis.env
kubectl create secret generic bastion-mysql-secret --namespace bastion --from-env-file=overlays/local/mysql/mysql.env
kubectl create secret generic bastion-redis-secret --namespace bastion --from-env-file=overlays/local/redis/redis.env
```

## Access

The bastion deployments in the `bastion` namespace proxy to the MySQL and Redis services, so you can reach them via `kubectl exec` or port-forward without exposing the data stores directly:

```sh
kubectl exec -it -n bastion deploy/mysql-bastion -c bastion -- \
  mysql -h "$MYSQL_HOST" -u "$MYSQL_USER" -p "$MYSQL_DATABASE"

kubectl exec -it -n bastion deploy/redis-bastion -c bastion -- redis-cli -h "$REDIS_HOST"
```

## Troubleshooting

**`host.k3d.internal` doesn't resolve** — check with:

```sh
kubectl run dns-test \
  --rm -it \
  --restart=Never \
  --image=busybox:1.36 \
  -- nslookup host.k3d.internal
```

This is a [known issue in k3d](https://k3d.io/stable/faq/faq/#host-k3d-internal-is-missing-or-not-working). Apply the patch:

```sh
kubectl apply -f overlays/local/coredns-custom.yaml
```

The IP in that file is hardcoded to the `k3d-homelab` Docker network's gateway. If the cluster was recreated and the network gateway changed, check it first and update the ConfigMap to match:

```sh
docker network inspect k3d-homelab -f '{{(index .IPAM.Config 0).Gateway}}'
```
