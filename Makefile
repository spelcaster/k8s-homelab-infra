.PHONY: cluster apply argocd status

cluster:
	k3d cluster create --config cluster/k3d.yaml

apply:
	kubectl apply -k overlays/local

argocd:
	./bootstrap/argocd/install.sh

status:
	kubectl get gatewayclass
	kubectl get gateway -A
	kubectl get pods -n envoy-gateway-system
