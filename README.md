# k3s-homelab

GitOps config for a three-node k3s homelab cluster.

- `platform/`: cluster components (Helm values and manifests)

No secrets are stored in this repo.

## cert-manager

```bash
helm upgrade --install cert-manager oci://quay.io/jetstack/charts/cert-manager \
  --version v1.22.0 -n cert-manager --create-namespace \
  -f platform/cert-manager/values.yaml --wait
kubectl apply -f platform/cert-manager/cluster-issuer-staging.yaml
kubectl apply -f platform/cert-manager/cluster-issuer-production.yaml
```

Both issuers read a Cloudflare API token from the `cloudflare-api-token` Secret
(key `api-token`) in the `cert-manager` namespace, created by hand.

## MetalLB

Gives each `LoadBalancer` service its own LAN IP from 192.168.1.160-192.168.1.200.

```bash
helm repo add metallb https://metallb.github.io/metallb
helm upgrade --install metallb metallb/metallb --version 0.16.2 \
  -n metallb-system --create-namespace -f platform/metallb/values.yaml --wait
kubectl apply -f platform/metallb/address-pool.yaml
```

| IP | Service |
|---|---|
| 192.168.1.160 | Traefik |
| 192.168.1.161 | Argo CD |

## Argo CD

```bash
helm repo add argo https://argoproj.github.io/argo-helm
helm upgrade --install argocd argo/argo-cd --version 10.20.13 \
  -n argocd --create-namespace -f platform/argocd/values.yaml --wait
```
