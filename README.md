# infra

Kubernetes manifests for my homelab cluster, managed with [k3d](https://k3d.io) and [Kustomize](https://kustomize.io).

## Stack

- **Cluster**: single-server, single-agent [k3d](https://k3d.io) cluster, Traefik disabled
- **Ingress**: [Envoy Gateway](https://gateway.envoyproxy.io) via the Kubernetes Gateway API
- **TLS**: [cert-manager](https://cert-manager.io) with a self-signed homelab root CA, used to issue server certs (e.g. MySQL)
- **Data stores**: MySQL (StatefulSet, TLS-enabled) and Redis (StatefulSet, password-protected)
- **Bastion**: `socat`-proxy deployments that expose MySQL and Redis for local access without touching the services directly

## Related repositories

- [services](https://github.com/spelcaster/k8s-homelab-services) - The apps that will be running on the homelab
- [ai](https://github.com/spelcaster/k8s-homelab-ai) - ai skills, subagents, etc used in common between service and infra repositories

## Layout

```
cluster/           k3d cluster definition
bootstrap/          cluster add-ons applied once, outside of app manifests
  envoy-gateway/      Envoy Gateway controller install
base/               Kustomize base, environment-agnostic resources
  gateway/            Gateway API GatewayClass/Gateway + namespace
  cert-manager/       self-signed ClusterIssuer, homelab root CA, CA ClusterIssuer
  mysql/              MySQL namespace, Service, StatefulSet, TLS cert + config
  redis/              Redis namespace, Service, StatefulSet
  bastion/            socat-proxy deployments for local DB/cache access
overlays/
  local/              local secrets (mysql.env, redis.env) layered on base
```

## Prerequisites

- [k3d](https://k3d.io)
- `kubectl`
- [cert-manager](https://cert-manager.io/docs/installation/) installed in the cluster (not included in this repo — install separately, e.g. via Helm, before applying `base/mysql`)

> **Known gap:** `base/cert-manager` (the self-signed CA and issuers) is not yet wired into `base/kustomization.yaml`. Until it is, apply it manually (`kubectl apply -k base/cert-manager`) after cert-manager is installed and before `make apply`, or the `mysql-server-tls` secret needed by the MySQL StatefulSet won't exist.

## Usage

```sh
# create the k3d cluster
make cluster

# install the Envoy Gateway controller
make bootstrap

# apply the local overlay (namespaces, workloads, generated secrets)
make apply

# check gateway/controller status
make status
```

Before the first `make apply`, create the env files consumed by the overlay's `secretGenerator` (these are git-ignored, so create them locally):

```sh
# overlays/local/mysql.env
MYSQL_ROOT_PASSWORD=...
MYSQL_DATABASE=...
MYSQL_USER=...
MYSQL_PASSWORD=...
```

```sh
# overlays/local/redis.env
REDIS_PASSWORD=...
```

## Access

The bastion deployments in the `bastion` namespace proxy to the MySQL and Redis services, so you can reach them via `kubectl exec` or port-forward without exposing the data stores directly:

```sh
kubectl exec -it -n bastion deploy/mysql-bastion -c bastion -- \
  mysql -h "$MYSQL_HOST" -u "$MYSQL_USER" -p "$MYSQL_DATABASE"

kubectl exec -it -n bastion deploy/redis-bastion -c bastion -- redis-cli -h "$REDIS_HOST"
```
