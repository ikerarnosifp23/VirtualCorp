# =========================================================
# Inventario Ansible generado por Terraform
# automation/ansible/inventories/proxmox_lxc.yml (no se edita a mano)
# =========================================================

locals {
  ansible_inventory = {
    all = {
      children = {
        proxmox_lxc = {
          children = {
            terraform_services = {
              hosts = {
                dhcp01 = {
                  hostname          = var.dhcp01.hostname
                  vcorp_mac_address = proxmox_virtual_environment_container.dhcp01.network_interface[0].mac_address
                  vcorp_network     = var.services_network
                  vcorp_ipv4_cidr   = var.dhcp01.address
                }
                dns01 = {
                  hostname          = var.dns01.hostname
                  vcorp_mac_address = proxmox_virtual_environment_container.dns01.network_interface[0].mac_address
                  vcorp_network     = var.services_network
                  # Sin IP: Kea se la da por reserva
                }
              }
            }
            kea_dhcp = {
              hosts = { dhcp01 = {} }
            }
            bind_dns = {
              hosts = { dns01 = {} }
            }
          }
        }
      }
    }
  }
}

resource "local_file" "ansible_inventory" {
  filename        = "${path.module}/../../../automation/ansible/inventories/proxmox_lxc.yml"
  content         = yamlencode(local.ansible_inventory)
  file_permission = "0644"

  depends_on = [
    proxmox_virtual_environment_container.dhcp01,
    proxmox_virtual_environment_container.dns01,
  ]
}
