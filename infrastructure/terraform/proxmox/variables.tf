# =========================================================
# Variables de Terraform - Proxmox (delegación 03)
# El token NO va aquí: se pasa con terraform.local.tfvars
# (ignorado por Git) o con TF_VAR_proxmox_api_token.
# =========================================================

variable "proxmox_endpoint" {
  description = "URL de la API de Proxmox (se llega por la VPN WireGuard)"
  type        = string
  default     = "https://10.3.0.133:8006/"
}

variable "proxmox_api_token" {
  description = "Token de la API con formato usuario@realm!id=secreto"
  type        = string
  sensitive   = true
}

variable "proxmox_insecure" {
  description = "Aceptar el certificado autofirmado de Proxmox (laboratorio)"
  type        = bool
  default     = true
}

variable "proxmox_node" {
  description = "Nombre del nodo de Proxmox"
  type        = string
  default     = "pve01"
}

variable "template_file_id" {
  description = "Plantilla LXC Debian 13 descargada en el nodo"
  type        = string
  default     = "local:vztmpl/debian-13-standard_13.1-2_amd64.tar.zst"
}

variable "ssh_public_key_files" {
  description = "Claves públicas autorizadas para root (profesor y alumno)"
  type        = list(string)
  default = [
    "../../../configs/ssh/vcorp_auditor.pub",
    "../../../configs/ssh/vcorp_sysadmin.pub",
  ]
}

variable "dhcp01" {
  description = "Plan del contenedor dhcp01"
  type = object({
    vm_id     = number
    hostname  = string
    address   = string
    gateway   = string
    dns       = list(string)
    domain    = string
    bridge    = string
    cores     = number
    memory    = number
    disk_size = number
    datastore = string
  })
  default = {
    vm_id     = 201
    hostname  = "dhcp01"
    address   = "10.3.0.136/26"
    gateway   = "10.3.0.129"
    dns       = ["8.8.8.8"]
    domain    = "vcorp.local"
    bridge    = "vmbr0"
    cores     = 1
    memory    = 512
    disk_size = 6
    datastore = "local-lvm"
  }
}

variable "dns01" {
  description = "Plan del contenedor dns01 (IPv4 por DHCP: reserva de Kea a 10.3.0.137)"
  type = object({
    vm_id       = number
    hostname    = string
    mac_address = string
    bridge      = string
    cores       = number
    memory      = number
    disk_size   = number
    datastore   = string
  })
  default = {
    vm_id = 202
    # MAC local (bit 02) y fija: 03 = delegación, 00:89 = 0x89 = 137 (.137)
    mac_address = "02:00:00:03:00:89"
    hostname    = "dns01"
    bridge      = "vmbr0"
    cores       = 1
    memory      = 512
    disk_size   = 6
    datastore   = "local-lvm"
  }
}

variable "services_network" {
  description = "Red de VirtualCorp a la que se conectan los contenedores (nombre del plan)"
  type        = string
  default     = "privada"
}
