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

Components without a Helm chart have a `kustomization.yaml` instead of `app.yaml`.

The `platform` ApplicationSet (`platform/argocd/manifests/platform-appset.yaml`)
creates one Argo CD Application per `platform/*/app.yaml`. To add a component,
add a folder. To upgrade one, change `version` in its `app.yaml`.

Changes on `main` sync automatically and manual drift is reverted. Pruning is
off, so resources removed from Git must be deleted by hand.

## Workloads

```
workloads/<app>/
  base/          # shared manifests
  envs/<stage>/  # Kustomize overlay, deployed to namespace <app>-<stage>
  kargo/         # Kargo Project, Warehouse and Stages
```

Kargo watches for new image versions and commits the tag to `envs/<stage>/`.
For podinfo, `test` is promoted automatically and `prod` by hand in Kargo.

## LAN IPs

MetalLB assigns addresses from 192.168.1.160-192.168.1.200.

| IP | Service |
|---|---|
| 192.168.1.160 | Traefik |
| 192.168.1.161 | Argo CD |
| 192.168.1.162 | OpenBao |
| 192.168.1.163 | Kargo |

TCP and UDP 7946 must be open between all nodes.

## HTTP routing

Web apps share the `lan` Gateway in the `gateway` namespace, served by Traefik on
192.168.1.160. It holds a wildcard certificate for `*.nekolabs.cc` and redirects
HTTP to HTTPS, so an app only needs an HTTPRoute:

```yaml
apiVersion: gateway.networking.k8s.io/v1
kind: HTTPRoute
metadata:
  name: my-app
spec:
  parentRefs:
    - name: lan
      namespace: gateway
      sectionName: https
  hostnames:
    - my-app.nekolabs.cc
  rules:
    - backendRefs:
        - name: my-app
          port: 80
```

k3s installs Traefik; `platform/traefik/traefik-config.yaml` overrides its values.

## DNS

ExternalDNS creates Cloudflare records in nekolabs.cc. HTTPRoute hostnames are
picked up automatically; a LoadBalancer service needs an annotation:

```yaml
external-dns.kubernetes.io/hostname: argocd.nekolabs.cc
```

It only changes records it created.

## OpenBao

Runs as one replica with its data on the TNAS over NFS (192.168.0.11,
/Volume1/k3s/openbao). It unseals itself with a 32-byte static key from the
`openbao-unseal` Secret (key `key`) in the `openbao` namespace, created by hand.
Losing that key makes the data unreadable.

## Secrets

External Secrets Operator copies values from OpenBao's `secret/` store (KV v2)
into Kubernetes Secrets. Each namespace can read only `secret/<namespace>/*`.
A namespace that needs secrets gets its own service account and store:

```yaml
apiVersion: v1
kind: ServiceAccount
metadata:
  name: openbao-reader
  namespace: my-app
---
apiVersion: external-secrets.io/v1
kind: SecretStore
metadata:
  name: openbao
  namespace: my-app
spec:
  provider:
    vault:
      server: https://bao.nekolabs.cc
      path: secret
      version: v2
      auth:
        kubernetes:
          mountPath: kubernetes
          role: eso-namespace
          serviceAccountRef:
            name: openbao-reader
---
apiVersion: external-secrets.io/v1
kind: ExternalSecret
metadata:
  name: database
  namespace: my-app
spec:
  refreshInterval: 1h
  secretStoreRef:
    kind: SecretStore
    name: openbao
  target:
    name: database
  data:
    - secretKey: password
      remoteRef:
        key: my-app/database
        property: password
```

The Cloudflare tokens are at `secret/cert-manager/cloudflare` and
`secret/external-dns/cloudflare` (field `api-token`).
Kargo's admin credentials are at `secret/kargo/admin` (fields `password-hash`, a
bcrypt hash, and `token-signing-key`).
The GitHub token Kargo pushes with is at `secret/kargo-shared-resources/github`
(field `token`).

OpenBao's Kubernetes auth, `eso-namespace` policy and `eso-namespace` role are
set up by hand, not from Git.

## Bootstrapping a new cluster

Install each component with Helm, using the versions in the `app.yaml` files, in
this order: cert-manager, MetalLB, Argo CD. For example:

```bash
helm upgrade --install cert-manager oci://quay.io/jetstack/charts/cert-manager \
  --version v1.22.0 -n cert-manager --create-namespace \
  -f platform/cert-manager/values.yaml --wait
```

Create these Secrets by hand. OpenBao needs a certificate and a DNS record before
External Secrets can reach it, so the Cloudflare tokens cannot come from OpenBao
the first time. External Secrets takes them over later.

| Namespace | Secret | Key |
|---|---|---|
| `cert-manager` | `cloudflare-api-token` | `api-token` |
| `external-dns` | `cloudflare-api-token` | `api-token` |
| `openbao` | `openbao-unseal` | `key` |

Then hand over to Argo CD:

```bash
kubectl apply -f platform/argocd/manifests/platform-appset.yaml
```
