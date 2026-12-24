# Secret values and user logins are deliberately not managed here.

resource "vault_mount" "secret" {
  path    = "secret"
  type    = "kv"
  options = { version = "2" }

  lifecycle {
    prevent_destroy = true
  }
}

resource "vault_policy" "admin" {
  name   = "admin"
  policy = <<-EOT
    path "*" {
      capabilities = ["create", "read", "update", "patch", "delete", "list", "sudo"]
    }
  EOT

  lifecycle {
    prevent_destroy = true
  }
}

# Lets workloads in this cluster log in with their service account.
resource "vault_auth_backend" "kubernetes" {
  type = "kubernetes"
  path = "kubernetes"

  lifecycle {
    prevent_destroy = true
  }
}

resource "vault_kubernetes_auth_backend_config" "kubernetes" {
  backend                = vault_auth_backend.kubernetes.path
  kubernetes_host        = "https://kubernetes.default.svc"
  disable_iss_validation = true
}

# Each namespace can read only secret/<namespace>/*.
resource "vault_policy" "eso_namespace" {
  name   = "eso-namespace"
  policy = <<-EOT
    path "secret/data/{{identity.entity.aliases.${vault_auth_backend.kubernetes.accessor}.metadata.service_account_namespace}}/*" {
      capabilities = ["read"]
    }
  EOT
}

resource "vault_kubernetes_auth_backend_role" "eso_namespace" {
  backend                          = vault_auth_backend.kubernetes.path
  role_name                        = "eso-namespace"
  bound_service_account_names      = ["openbao-reader"]
  bound_service_account_namespaces = ["*"]
  token_policies                   = [vault_policy.eso_namespace.name]
  token_ttl                        = 3600
}
