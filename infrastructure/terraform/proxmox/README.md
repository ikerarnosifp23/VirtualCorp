# Terraform - Proxmox (delegación 03)

Crea los contenedores LXC `dhcp01` y `dns01` en pve01 y genera el inventario de Ansible. Versiones: Terraform 1.17.2, proveedor bpg/proxmox 0.112.0 y hashicorp/local 2.9.1.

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

O todo junto desde la raíz del repo con `make deploy_dns` (o `make deploy_dhcp`, que hace lo mismo).

## Ficheros

| Fichero | Qué tiene |
|---|---|
| `main.tf` | proveedores y el contenedor dhcp01 |
| `dns01.tf` | el contenedor dns01 |
| `inventory.tf` | genera el inventario de Ansible |
| `variables.tf` | todos los valores (IDs, MAC, recursos...) |

## Contenedores

| Dato | dhcp01 | dns01 |
|---|---|---|
| ID | 201 | 202 |
| Plantilla | debian-13-standard_13.1-2 | debian-13-standard_13.1-2 |
| Tipo | sin privilegios, con `nesting` | sin privilegios, con `nesting` |
| Recursos | 1 núcleo, 512 MB, 6 GB | 1 núcleo, 512 MB, 6 GB |
| Red | vmbr0, 10.3.0.136/26 fija | vmbr0, por DHCP |
| MAC | la pone Proxmox | 02:00:00:03:00:89 (fija) |
| Claves SSH de root | vcorp_auditor y vcorp_sysadmin | vcorp_auditor y vcorp_sysadmin |

dhcp01 tiene la IP fija porque es el servidor DHCP y no puede pedírsela a sí mismo. dns01 la pide por DHCP y Kea le da siempre 10.3.0.137 por su MAC.

La MAC de dns01 la he elegido yo: `02` es el primer byte de una MAC "local" (no es de ningún fabricante, así no choca con nada), `03` es la delegación y `89` es 137 en hexadecimal, el último número de su IP. dns01 se crea después de dhcp01 (`depends_on`).

## Inventario generado

`inventory.tf` usa el proveedor `hashicorp/local` para escribir `automation/ansible/inventories/proxmox_lxc.yml` con `yamlencode`. Tiene estos grupos:

```
proxmox_lxc
├── terraform_services   (dhcp01 y dns01, con su MAC y su red)
├── kea_dhcp             (dhcp01)
└── bind_dns             (dns01)
```

Las MAC salen de lo que devuelve Proxmox, no están copiadas a mano. Este fichero no se edita a mano y está en `.gitignore`: se vuelve a generar con cada `terraform apply`.

## Qué no se sube a Git

`terraform.tfstate`, `.terraform/`, `terraform.local.tfvars` y el inventario generado. Sí se sube `.terraform.lock.hcl`.
