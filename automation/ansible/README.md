# Actividad 3 - Ansible y VPN WireGuard

Iker Arnosi - Delegación 03 (10.3.0.0/16)

## Cómo se usa

Todo se ejecuta desde `automation/ansible` en mi ordenador (el nodo de control):

```bash
ansible-playbook playbooks/start_routers.yml        # arrancar los 4 routers
ansible-playbook playbooks/stop_routers.yml         # apagarlos de forma ordenada
ansible-playbook playbooks/configure_wireguard.yml  # configurar la VPN
```

Antes hay que instalar Ansible, `wireguard-tools`, `python3-paramiko` y las colecciones:

```bash
ansible-galaxy collection install ansible.netcommon community.routeros
```

## Parte 1: arrancar y apagar los routers

- `inventories/lab.yml`: inventario con `localhost` (donde se ejecuta VBoxManage) y la lista de los 4 routers.
- `roles/start_vm`: mira el estado de la VM y solo la arranca si no está encendida.
- `roles/stop_vm`: si está encendida, manda el apagado ACPI y espera a que quede en `poweroff`.
- `playbooks/start_routers.yml` y `stop_routers.yml`: aplican el rol a cada router con un bucle.

Comprobación de idempotencia (cada playbook ejecutado dos veces):

| Ejecución | Resultado |
|---|---|
| Arrancar (1ª) | changed=4 |
| Arrancar (2ª) | changed=0, skipped=4 |
| Apagar (1ª) | changed=4 |
| Apagar (2ª) | changed=0, skipped=8 |

## Parte 2: VPN WireGuard

### Diseño

| Dato | Valor |
|---|---|
| Red del túnel | 10.3.10.0/24 (no choca con ninguna red de la delegación) |
| Servidor (mikrotik0, interfaz `wg-vcorp`) | 10.3.10.1/24 |
| Puerto UDP | 51820 |
| Cliente (`cliente1`) | 10.3.10.2/32 |
| Endpoint del cliente | 127.0.0.1:51820 |

Las variables están en `inventories/group_vars/all/wireguard.yml`, separadas de las tareas y sin ningún secreto.

### Redes autorizadas (AllowedIPs)

Es un **túnel dividido**: solo pasan por la VPN las redes de VirtualCorp que he autorizado. El resto (Internet) sale directo.

- `10.3.10.0/24`: el propio túnel.
- `10.3.0.128/26`: zona privada (pve01, dbsrv, infosrv).
- `10.3.0.224/28`: enlaces entre routers (rt0_1, rt1_2, rt2_3).

He elegido estas porque son las que hoy tienen equipos con IP. Las plantas todavía no tienen DHCP. Para dar acceso a otra red solo hay que añadirla a `wg_allowed_networks` y volver a ejecutar el playbook.

### Cómo funciona el playbook

`playbooks/configure_wireguard.yml` hace tres cosas, en este orden:

1. **Claves del cliente** (`roles/wireguard_client/tasks/keys.yml`): genera la clave privada con `wg genkey` y la pública con `wg pubkey`. Solo las crea si no existen. Se guardan en `artifacts/vpn/`, que Git ignora, con permisos 600.
2. **Servidor** (`roles/wireguard_server`): en mikrotik0 crea la interfaz, la dirección, el peer, la lista de redes y las reglas de firewall. Antes de crear cada cosa comprueba si ya existe, así que no se duplica nada. También crea el reenvío UDP de VirtualBox.
3. **Fichero del cliente** (`roles/wireguard_client/tasks/config.yml`): escribe `artifacts/vpn/cliente1.conf` con la clave pública que genera RouterOS.

Las tareas que leen o escriben claves privadas llevan `no_log: true`. Me conecto a mikrotik0 con `network_cli` y `community.routeros.command` (usuario `sysadmin+cet1024w`, que es `sysadmin` sin colores, como recomienda la colección).

### Reenvío UDP

mikrotik0 tiene la NIC1 en NAT de VirtualBox. He añadido la regla `vcorp-wg,udp,127.0.0.1,51820,,51820`, que reenvía el puerto UDP 51820 de mi ordenador al 51820 de mikrotik0. Escucha solo en 127.0.0.1, porque el cliente está en el mismo ordenador.

### Reglas de firewall añadidas en mikrotik0

| Regla | Qué hace |
|---|---|
| `vcorp-wg-input` | input: acepta UDP 51820 (WireGuard). Va al principio |
| `vcorp-wg-fwd-allow` | forward: lo que entra por `wg-vcorp` hacia la lista `vcorp-vpn-permitidas` se acepta |
| `vcorp-wg-fwd-drop` | forward: el resto de lo que entra por el túnel se descarta |

### Rutas de vuelta

No he puesto NAT entre el túnel y la red interna. La red 10.3.10.0/24 está conectada a mikrotik0 y RIP la anuncia sola (`redistribute=connected,rip`). He comprobado que mikrotik3 tiene la ruta `DAr 10.3.10.0/24` aprendida por RIP.

### Activar el túnel en el cliente

```bash
sudo install -m 600 artifacts/vpn/cliente1.conf /etc/wireguard/cliente1.conf
sudo wg-quick up cliente1
```

## Pruebas

Las salidas están en `docs/evidencias/vpn.txt`.

- **Playbook ejecutado dos veces:** la 2ª da `changed=0`, sin duplicados.
- **Handshake:** se hace, y se ve en `wg show` y en `/interface wireguard peers`.
- **Ping por la VPN:** responden 10.3.10.1, mikrotik0, mikrotik1, mikrotik2, mikrotik3 y pve01.
- **SSH a pve01 (10.3.0.133) por la VPN:** responde `pve01`.
- **Túnel dividido:** `1.1.1.1` y `10.3.1.1` (no autorizada) salen por mi tarjeta normal, no por `cliente1`.
- **Persistencia:** después de bajar y subir el túnel y reiniciar mikrotik0, la configuración sigue y el handshake vuelve a hacerse.

## Problemas

- **`wg-quick` no podía leer el `.conf` desde mi carpeta (Permission denied).** AppArmor de Ubuntu solo le deja leer `/etc/wireguard`. Lo copio ahí con permisos 600.
- **Ansible no leía bien las respuestas de RouterOS por los colores.** He usado el usuario `sysadmin+cet1024w`.
- **El primer ping a pve01 fallaba.** pve01 estaba apagado y tarda 1-2 minutos en arrancar.

# Actividad 4 - DHCP con Kea

## Cómo se despliega

```bash
make deploy_dhcp
```

Primero Terraform crea dhcp01 y después se ejecuta `playbooks/configure_dhcp_dns.yml`, que tiene 3 partes:

1. **vbox_macs:** pone en VirtualBox la MAC del plan a cada servidor e impresora.
2. **kea_dhcp:** instala Kea en dhcp01, escribe la configuración (la valida con `kea-dhcp4 -t` antes de guardarla) y solo reinicia Kea si la configuración cambia.
3. **dhcp_relay:** crea en los routers los relays que faltan, corrige los que están mal y no toca los que ya están bien.

## Plan de direcciones

`configs/address-plan.tsv` es la única fuente de las IPs fijas. Kea saca de ahí las reservas. Las MAC siguen la regla `08:00:27:03:<3r octeto en hex>:<4o octeto en hex>`. pve01, dhcp01 y dns01 tienen la IP puesta en el propio equipo, porque tienen que arrancar antes que el DHCP.

## Ámbitos (inventories/group_vars/dhcp/kea.yml)

| Red | Subred | Gateway | Pool |
|---|---|---|---|
| privada | 10.3.0.128/26 | 10.3.0.129 | .150 - .190 |
| dmz | 10.3.0.192/27 | 10.3.0.193 | .210 - .222 |
| pl0 | 10.3.0.0/25 | 10.3.0.1 | .70 - .126 |
| pl1 | 10.3.1.0/24 | 10.3.1.1 | .100 - .250 |
| pl2 | 10.3.2.0/24 | 10.3.2.1 | .100 - .250 |
| pl3 | 10.3.3.0/25 | 10.3.3.1 | .70 - .126 |
| pl3_direccio | 10.3.3.128/25 | 10.3.3.129 | .140 - .250 |

Todos los ámbitos dan el DNS 10.3.0.137 (dns01, de la próxima actividad) y el dominio vcorp.local. Los pools no se solapan con las reservas. Los enlaces entre routers no tienen ámbito.

## Relays (inventories/host_vars/)

| Router | Relay | Interfaz | Dirección local |
|---|---|---|---|
| mikrotik0 | vcorp-dmz / vcorp-privada | ether3 / ether4 | 10.3.0.193 / 10.3.0.129 |
| mikrotik1 | vcorp-planta00 | ether4 | 10.3.0.1 |
| mikrotik2 | vcorp-planta01 / vcorp-planta02 | ether4 / ether5 | 10.3.1.1 / 10.3.2.1 |
| mikrotik3 | vcorp-planta03 / vcorp-direccio | ether3 / ether4 | 10.3.3.1 / 10.3.3.129 |

Todos apuntan a 10.3.0.136. A mikrotik1, 2 y 3 se llega por la VPN.

## Pruebas

En `docs/evidencias/dhcp-clientes.txt` y `dhcp-reserva.txt`:

- Kea activo en 10.3.0.136:67 con 7 ámbitos y sin errores.
- Un cliente por red, arrancado de uno en uno: cada uno recibe la IP de su red (reserva o pool).
- dbsrv recibe 10.3.0.134 también después de reiniciar, con gateway 10.3.0.129 y DNS 10.3.0.137.
- El playbook ejecutado dos veces da `changed=0` y el segundo `terraform plan` da `No changes`.

## Problemas

- **El contenedor no tenía red.** La red interna de VirtualBox descarta las tramas con otra MAC. Lo he solucionado poniendo la tarjeta de pve01 en modo promiscuo (`--nicpromisc1 allow-all`), y ahora está en `deploy_pve01.sh`.
- **Los clones tenían MAC aleatorias.** Les pongo la del plan con el rol `vbox_macs`.
- **La red del instituto cortaba algunas descargas** (Terraform y la plantilla). Repitiendo la descarga funcionó.
- **Los escritorios se llaman `tpl-debian-desktop`.** Heredan el nombre del template. Queda pendiente cambiarlo.
