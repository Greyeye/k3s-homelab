# Adopts what already exists. Harmless once imported, and rebuilds the state if
# it is ever lost. Remove this file when configuring a new, empty OpenBao.
import {
  to = vault_mount.secret
  id = "secret"
}

import {
  to = vault_policy.admin
  id = "admin"
}

import {
  to = vault_auth_backend.kubernetes
  id = "kubernetes"
}

import {
  to = vault_kubernetes_auth_backend_config.kubernetes
  id = "auth/kubernetes/config"
}

import {
  to = vault_policy.eso_namespace
  id = "eso-namespace"
}

import {
  to = vault_kubernetes_auth_backend_role.eso_namespace
  id = "auth/kubernetes/role/eso-namespace"
}
