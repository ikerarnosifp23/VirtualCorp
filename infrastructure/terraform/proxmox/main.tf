# =========================================================
# VirtualCorp - Proxmox (delegación 03)
# Contenedor LXC dhcp01 para Kea DHCP
# =========================================================

terraform {
  required_version = ">= 1.6"

  required_providers {
    proxmox = {
      source  = "bpg/proxmox"
      version = "~> 0.112.0"
    }
    local = {
      source  = "hashicorp/local"
      version = "~> 2.5"
    }
  }
}

provider "proxmox" {
  endpoint  = var.proxmox_endpoint
  api_token = var.proxmox_api_token
  insecure  = var.proxmox_insecure
}

locals {
  ssh_keys = [for f in var.ssh_public_key_files : trimspace(file("${path.module}/${f}"))]
}

resource "proxmox_virtual_environment_container" "dhcp01" {
  description = "Kea DHCP - gestionado por Terraform"
  node_name   = var.proxmox_node
  vm_id       = var.dhcp01.vm_id
  tags        = ["vcorp", "dhcp"]

  # Contenedor sin privilegios. Debian 13 con systemd necesita nesting.
  unprivileged  = true
  start_on_boot = true
  started       = true

  features {
    nesting = true
  }

  operating_system {
    template_file_id = var.template_file_id
    type             = "debian"
  }

  cpu {
    cores = var.dhcp01.cores
  }

  memory {
    dedicated = var.dhcp01.memory
  }

  disk {
    datastore_id = var.dhcp01.datastore
    size         = var.dhcp01.disk_size
  }

  network_interface {
    name   = "eth0"
    bridge = var.dhcp01.bridge
  }

  initialization {
    hostname = var.dhcp01.hostname

    ip_config {
      ipv4 {
        address = var.dhcp01.address
        gateway = var.dhcp01.gateway
      }
    }

    dns {
      domain  = var.dhcp01.domain
      servers = var.dhcp01.dns
    }

    user_account {
      keys = local.ssh_keys
    }
  }
}

output "dhcp01_ip" {
  description = "Dirección de dhcp01"
  value       = var.dhcp01.address
}
