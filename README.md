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
```

The issuer reads a Cloudflare API token from the `cloudflare-api-token` Secret
(key `api-token`) in the `cert-manager` namespace, created by hand.
