# =========================================================
# Contenedor LXC dns01 para BIND9
# IPv4 por DHCP: Kea le da 10.3.0.137 por reserva (MAC fija)
# =========================================================

resource "proxmox_virtual_environment_container" "dns01" {
  description = "BIND9 DNS - gestionado por Terraform"
  node_name   = var.proxmox_node
  vm_id       = var.dns01.vm_id
  tags        = ["vcorp", "dns"]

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
    cores = var.dns01.cores
  }

  memory {
    dedicated = var.dns01.memory
  }

  disk {
    datastore_id = var.dns01.datastore
    size         = var.dns01.disk_size
  }

  network_interface {
    name        = "eth0"
    bridge      = var.dns01.bridge
    mac_address = var.dns01.mac_address
  }

  initialization {
    hostname = var.dns01.hostname

    ip_config {
      ipv4 {
        address = "dhcp"
      }
    }

    user_account {
      keys = local.ssh_keys
    }
  }

  # dhcp01 tiene que existir antes: dns01 pide su IP por DHCP
  depends_on = [proxmox_virtual_environment_container.dhcp01]
}
