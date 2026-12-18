.PHONY: cluster bootstrap apply status

cluster:
	k3d cluster create --config cluster/k3d.yaml

bootstrap:
	kubectl apply --server-side -k bootstrap/envoy-gateway
	kubectl wait -n envoy-gateway-system deployment/envoy-gateway --for=condition=Available --timeout=300s

apply:
	kubectl apply -k overlays/local

status:
	kubectl get gatewayclass
	kubectl get gateway -A
	kubectl get pods -n envoy-gateway-system
