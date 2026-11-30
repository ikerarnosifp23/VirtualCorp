# Terraform - Proxmox (delegación 03)

Crea el contenedor LXC `dhcp01` en pve01. Versión usada: Terraform 1.17.2, proveedor bpg/proxmox 0.112.0.

## Preparación (una sola vez, en pve01)

```bash
pveam download local debian-13-standard_13.1-2_amd64.tar.zst
pveum role add TerraformLXC -privs 'Datastore.AllocateSpace Datastore.AllocateTemplate Datastore.Audit SDN.Use Sys.Audit VM.Allocate VM.Audit VM.Config.CPU VM.Config.Disk VM.Config.Memory VM.Config.Network VM.Config.Options VM.PowerMgmt VM.Console'
pveum user add terraform@pve
pveum aclmod / -user terraform@pve -role TerraformLXC
pveum user token add terraform@pve tf --privsep 0
```

El token lo guardo en `terraform.local.tfvars` (permisos 600, ignorado por Git):

    proxmox_api_token = "terraform@pve!tf=SECRETO"


## Uso

Con la VPN WireGuard activa:

```bash
terraform init
terraform fmt -recursive
terraform validate
terraform plan  -var-file=terraform.local.tfvars
terraform apply -var-file=terraform.local.tfvars
```

O todo junto desde la raíz del repo con `make deploy_dhcp`.

## dhcp01

| Dato | Valor |
|---|---|
| ID | 201 |
| Plantilla | debian-13-standard_13.1-2_amd64.tar.zst |
| Tipo | sin privilegios, con `nesting` (lo necesita systemd en Debian 13) |
| Recursos | 1 núcleo, 512 MB, 6 GB en local-lvm |
| Red | vmbr0 (red privada), 10.3.0.136/26, gateway 10.3.0.129, DNS 8.8.8.8 |
| Arranque | automático con Proxmox |
| Claves SSH de root | vcorp_auditor y vcorp_sysadmin |

Todos los valores están en `variables.tf`.

## Qué no se sube a Git

`terraform.tfstate`, `.terraform/` y `terraform.local.tfvars`. Sí se sube `.terraform.lock.hcl`.
