terraform {
  required_version = ">= 1.8"

  required_providers {
    vault = {
      source  = "hashicorp/vault"
      version = "~> 5.14"
    }
  }

  # Encrypted state on the NAS, over SMB.
  backend "local" {
    path = "//TNAS/tofu/openbao.tfstate"
  }

  encryption {
    key_provider "pbkdf2" "main" {
      passphrase = var.state_passphrase
    }
    method "aes_gcm" "main" {
      keys = key_provider.pbkdf2.main
    }
    state {
      method   = method.aes_gcm.main
      enforced = true
    }
    plan {
      method   = method.aes_gcm.main
      enforced = true
    }
  }
}

variable "state_passphrase" {
  description = "Encrypts the state. Set through TF_VAR_state_passphrase."
  type        = string
  sensitive   = true
}

variable "openbao_address" {
  type    = string
  default = "https://bao.nekolabs.cc"
}

# The password comes from TERRAFORM_VAULT_PASSWORD.
provider "vault" {
  address = var.openbao_address

  auth_login_userpass {
    username = "greyeye"
  }
}
