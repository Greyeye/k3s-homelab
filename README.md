# k3s-homelab

GitOps config for a three-node k3s homelab cluster, managed by Argo CD.
No secrets are stored in this repo.

## Layout

```
platform/<name>/
  app.yaml      # namespace, chart repo, chart, version
  values.yaml   # Helm values
  manifests/    # extra manifests, at least one file
```

The `platform` ApplicationSet (`platform/argocd/manifests/platform-appset.yaml`)
creates one Argo CD Application per `platform/*/app.yaml`. To add a component,
add a folder. To upgrade one, change `version` in its `app.yaml`.

Changes on `main` sync automatically and manual drift is reverted. Pruning is
off, so resources removed from Git must be deleted by hand.

## LAN IPs

MetalLB assigns addresses from 192.168.1.160-192.168.1.200.

| IP | Service |
|---|---|
| 192.168.1.160 | Traefik |
| 192.168.1.161 | Argo CD |
| 192.168.1.162 | OpenBao |

TCP and UDP 7946 must be open between all nodes.

## DNS

ExternalDNS creates Cloudflare records in nekolabs.cc. Ingress hostnames are
picked up automatically; a LoadBalancer service needs an annotation:

```yaml
external-dns.kubernetes.io/hostname: argocd.nekolabs.cc
```

It only changes records it created. It reads its own `cloudflare-api-token`
Secret (key `api-token`) in the `external-dns` namespace, created by hand.

## OpenBao

Runs as one replica with its data on the TNAS over NFS (192.168.0.11,
/Volume1/k3s/openbao). It unseals itself with a 32-byte static key from the
`openbao-unseal` Secret (key `key`) in the `openbao` namespace, created by hand.
Losing that key makes the data unreadable.

## Secrets

External Secrets Operator copies values from OpenBao's `secret/` store (KV v2)
into Kubernetes Secrets. Reference them through the `openbao` ClusterSecretStore:

```yaml
apiVersion: external-secrets.io/v1
kind: ExternalSecret
metadata:
  name: my-app
spec:
  refreshInterval: 1h
  secretStoreRef:
    kind: ClusterSecretStore
    name: openbao
  target:
    name: my-app
  data:
    - secretKey: password
      remoteRef:
        key: my-app
        property: password
```

OpenBao's Kubernetes auth, policy and role are set up by hand, not from Git.

## Bootstrapping a new cluster

Install each component with Helm, using the versions in the `app.yaml` files, in
this order: cert-manager, MetalLB, Argo CD. For example:

```bash
helm upgrade --install cert-manager oci://quay.io/jetstack/charts/cert-manager \
  --version v1.22.0 -n cert-manager --create-namespace \
  -f platform/cert-manager/values.yaml --wait
```

Create the `cloudflare-api-token` Secret (key `api-token`) in the `cert-manager`
namespace by hand, then hand over to Argo CD:

```bash
kubectl apply -f platform/argocd/manifests/platform-appset.yaml
```
