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

## Tallyman

Validates Kargo promotions by diffing rendered manifests (source:
github.com/Greyeye/tallyman). It runs as `tallyman-test` (tallyman-test.nekolabs.cc)
and `tallyman` (tallyman.nekolabs.cc). Each `workloads/tallyman/envs/<stage>` is a
small chart that depends on the `oci://ghcr.io/greyeye/charts/tallyman` chart, so Kargo
promotes new releases by changing the dependency version. Tallyman's own promotions
are not validated by Tallyman.

Create these by hand for each of `tallyman-test` and `tallyman-prod`, in OpenBao at
`secret/<namespace>/config`:

| Key | Value |
|---|---|
| `token` | Random string. Kargo sends it in `X-Tallyman-Token`. |
| `argocd-token` | `argocd account generate-token --account tallyman` (read-only account in `platform/argocd/values.yaml`). |

The image and chart packages on ghcr.io must be public, or Argo CD and the cluster need pull credentials.
Rules for what counts as an expected change are in `ignore-rules.yaml`.

### httpbin: the Tallyman test app

`workloads/httpbin` deploys the httpbin chart from greyeyelabs/helm-charts
(httpbin-test.nekolabs.cc, httpbin.nekolabs.cc). Its `test` stage is gated by
`tallyman-test`: Kargo pushes the new chart version to a `candidate/...` branch,
asks Tallyman for a verdict, then pushes to `main` on `pass` or opens a PR on `review`
and waits for it to be merged. Each chart release is a test case.

Kargo reads Tallyman tokens from `sharedSecret('tallyman')`, one key per instance
(`test`, `prod`). Copy each instance's `token` to OpenBao:

| From | To (key `token`) |
|---|---|
| `secret/tallyman-test/config` | `secret/kargo-shared-resources/tallyman/test` |
| `secret/tallyman-prod/config` | `secret/kargo-shared-resources/tallyman/prod` |

A pipeline picks the instance with its `tallyman` var (`test` or `prod`).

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

## TLS inside the cluster

ClusterIssuer `openbao` signs certificates with OpenBao's intermediate CA
(set up in tofu-homelab, `openbao/pki.tf`). Any name is allowed, so a
Certificate can use the Service's names:

```yaml
apiVersion: cert-manager.io/v1
kind: Certificate
metadata:
  name: myapp-tls
spec:
  secretName: myapp-tls
  dnsNames: [myapp, myapp.myapp-prod.svc, myapp.myapp-prod.svc.cluster.local]
  privateKey: {algorithm: ECDSA, size: 384}
  issuerRef: {kind: ClusterIssuer, name: openbao}
```

trust-manager puts the root CA in a ConfigMap in every namespace:

| ConfigMap | Key | Contains | Use |
|---|---|---|---|
| `homelab-ca` | `ca.crt` | homelab root only | a client's CA file or `caBundle` |
| `homelab-ca-bundle` | `ca-certificates.crt` | public CAs + homelab root | mount over `/etc/ssl/certs/ca-certificates.crt`, or set `SSL_CERT_FILE` |

The intermediate CA expires on 25 Dec 2031; sign a new one before then.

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
kubectl apply -f platform/argocd/manifests/projects.yaml
kubectl apply -f platform/argocd/manifests/platform-appset.yaml
```
