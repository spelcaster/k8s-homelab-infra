# infra

Kubernetes manifests for my homelab cluster, managed with [k3d](https://k3d.io) and [Kustomize](https://kustomize.io).

## Stack

- **Cluster**: single-server, single-agent [k3d](https://k3d.io) cluster, Traefik disabled
- **Ingress**: [Envoy Gateway](https://gateway.envoyproxy.io) via the Kubernetes Gateway API
- **TLS**: [cert-manager](https://cert-manager.io) with a self-signed homelab root CA, used to issue server certs (e.g. MySQL)
- **Data stores**: MySQL (StatefulSet, TLS-enabled) and Redis (StatefulSet, password-protected)
- **Bastion**: `socat`-proxy deployments that expose MySQL and Redis for local access without touching the services directly
- **Secrets**: created externally with `kubectl create secret`; no `secretGenerator` in the overlay. [OpenBAO](https://openbao.org) is planned to take over secret delivery
- **GitOps**: migrating to [ArgoCD](https://argo-cd.readthedocs.io) for declarative delivery (`bootstrap/argocd`, `cluster/applications`) — not yet wired up

## Related repositories

- [services](https://github.com/spelcaster/k8s-homelab-services) - The apps that will be running on the homelab
- [ai](https://github.com/spelcaster/k8s-homelab-ai) - ai skills, subagents, etc used in common between service and infra repositories

## Layout

```
cluster/
  k3d.yaml            k3d cluster definition
  applications/       ArgoCD Application manifests (WIP, not yet applied)
bootstrap/          cluster add-ons applied once, outside of app manifests
  envoy-gateway/      Envoy Gateway controller install
  argocd/             ArgoCD Helm values (WIP, not yet wired into `make bootstrap`)
base/               Kustomize base, environment-agnostic resources
  gateway/            Gateway API GatewayClass/Gateway + namespace
  cert-manager/       self-signed ClusterIssuer, homelab root CA, CA ClusterIssuer
  mysql/              MySQL namespace, Service, StatefulSet, TLS cert + config
  redis/              Redis namespace, Service, StatefulSet
  bastion/            socat-proxy deployments for local DB/cache access
overlays/
  local/              local overlay composing mysql, redis, bastion, gateway
    mysql/              mysql kustomization + mysql.env.example template
    redis/              redis kustomization + redis.env.example template
```

## Prerequisites

- [k3d](https://k3d.io)
- `kubectl`
- [cert-manager](https://cert-manager.io/docs/installation/) installed in the cluster (not included in this repo — install separately, e.g. via Helm, before applying `base/mysql`)

> **Known gap:** `base/cert-manager` (the self-signed CA and issuers) is not yet wired into `base/kustomization.yaml`. Until it is, apply it manually (`kubectl apply -k base/cert-manager`) after cert-manager is installed and before `make apply`, or the `mysql-server-tls` secret needed by the MySQL StatefulSet won't exist.

> **Known gap:** `bootstrap/argocd` and `cluster/applications` are placeholders for the move to ArgoCD-managed GitOps and are not yet applied by `make bootstrap`/`make apply`.

## Usage

```sh
# create the k3d cluster
make cluster

# install the Envoy Gateway controller
make bootstrap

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
