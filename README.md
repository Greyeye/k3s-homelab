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

## OpenTofu

`tofu/openbao/` manages OpenBao's policies, Kubernetes login and secret store.
Argo CD does not apply it; run it by hand from PowerShell:

```powershell
cd tofu/openbao
$env:TF_VAR_state_passphrase = [Net.NetworkCredential]::new('', (Read-Host 'State passphrase' -AsSecureString)).Password
$env:TERRAFORM_VAULT_PASSWORD = [Net.NetworkCredential]::new('', (Read-Host 'OpenBao password' -AsSecureString)).Password
tofu init
tofu plan -out openbao.tfplan
tofu apply openbao.tfplan
```

Secret values and user logins are not managed here. The state is encrypted.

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
