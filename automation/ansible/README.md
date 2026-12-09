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

## Ámbitos (inventories/group_vars/kea_dhcp/kea.yml)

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
- **Los escritorios se llaman `tpl-debian-desktop`.** Heredan el nombre del template (también los servidores, que se llamaban `tpl-debian-server`). Lo he arreglado después con `make set_hostnames` (`playbooks/set_hostnames.yml`): mira en VirtualBox qué equipos están encendidos y su MAC, busca su IP en las concesiones de Kea, y les pone su nombre y la línea `127.0.1.1` de `/etc/hosts`. Se hace por tandas para no llenar la RAM. Evidencia en `docs/evidencias/nombres-equipos.txt`.

# Actividad 5 - DNS con BIND9

Delegación: **ikerarnosifp23**. Zonas: `ikerarnosifp23.lan`, `ikerarnosifp23.com` y las subzonas `planta00` a `planta03` de `.lan`.

## Cómo se despliega

```bash
make deploy_dns
```

Terraform crea dhcp01 y dns01 y genera el inventario `inventories/proxmox_lxc.yml`. Después se ejecuta `playbooks/configure_dhcp_dns.yml`, que ahora tiene 5 partes:

1. **vbox_macs:** igual que en la actividad 4.
2. **kea_dhcp:** igual que antes, pero ahora también añade las reservas de los servicios creados con Terraform.
3. **dhcp_relay:** igual que en la actividad 4.
4. **Reinicio de dns01:** si dns01 no contesta en 10.3.0.137 (la primera vez coge una IP del pool), se reinicia con `pct reboot 202` desde pve01 para que pida la IP reservada. Si ya contesta, se salta.
5. **bind_dns:** instala y configura BIND9 en dns01.

`ansible.cfg` ahora carga toda la carpeta `inventories/`, así se juntan `lab.yml` (routers, pve01) y el inventario de Terraform.

## Reservas de Kea para dns01

En `configs/address-plan.tsv` dhcp01 y dns01 tienen el tipo `terraform` y no tienen MAC, porque la MAC la sabe Terraform. El rol `kea_dhcp` recorre el grupo `terraform_services` y para cada equipo coge:

- la MAC y la red del inventario de Terraform,
- la IP de `inventories/group_vars/all/terraform_services.yml` (`terraform_service_ip_assignments`).

Antes de escribir la configuración comprueba que la MAC tiene buen formato, que la red existe en Kea, que hay una sola IP para el equipo y que la IP no está dentro del pool. dhcp01 también tiene su reserva (con su IP fija, que sale del inventario), aunque no la usa porque no pide IP por DHCP.

## Zonas

Todos los registros salen del plan de direcciones, no hay ninguna IP escrita a mano en las plantillas.

| Zona | Qué tiene |
|---|---|
| ikerarnosifp23.lan | servidores de la red privada y de la DMZ (pve01, dbsrv, infosrv, dhcp01, dns01, websrv) y la delegación de las 4 plantas |
| ikerarnosifp23.com | websrv y `www` (CNAME a websrv) |
| planta00.ikerarnosifp23.lan | expo1-4 y `printer` |
| planta01.ikerarnosifp23.lan | p1web1, p1data1, p1web2, p1data2 y `printer` |
| planta02.ikerarnosifp23.lan | p2web1, p2data1 y `printer` |
| planta03.ikerarnosifp23.lan | `printer` (dirección va dentro de la planta 3) |

Las impresoras se llaman `printer0..3` en el plan, pero en su zona se publican como `printer`, por ejemplo `printer.planta02.ikerarnosifp23.lan`. En la `.com` solo va la DMZ, porque es lo único que tendría que verse desde fuera.

Valores del SOA: TTL 3600, refresh 3600, retry 900, expire 604800 y TTL negativo 300. El número de serie se calcula con un hash de los datos del plan, así solo cambia cuando cambia algo y una segunda ejecución no reescribe las zonas.

## Seguridad de BIND

- `acl vcorp` = localhost + 10.3.0.0/16 (todas las redes de la delegación y la VPN 10.3.10.0/24).
- Solo `vcorp` puede consultar y usar la recursión (`allow-query`, `allow-recursion`, `allow-query-cache`). Así no es un resolvedor abierto.
- `allow-transfer { none; }`: nadie puede descargarse las zonas enteras.
- Lo que no es nuestro se reenvía a 8.8.8.8 con `forward only`.
- No escucha en IPv6 y no enseña la versión.

Las zonas se validan con `named-checkzone` y la configuración con `named-checkconf` antes de guardarlas. Si algo está mal, Ansible no lo copia y BIND sigue con la configuración anterior. Solo se recarga BIND (`rndc reload`) cuando cambia algo.

## Pruebas

Ficheros en `docs/evidencias/`:

- `dns-zonas.txt`: las 6 zonas dan su SOA y su NS desde el portátil por la VPN.
- `dns-registros.txt`: 14 nombres de todas las zonas dan la IP del plan.
- `dns-externo.txt`: example.com y google.com se resuelven por el reenviador.
- `dns-recursion.txt`: desde una IP de fuera (192.168.99.1, puesta un momento en dhcp01) las consultas dan `REFUSED`; desde 10.3.0.136 dan `NOERROR`.
- `dns-clientes.txt`: un equipo de cada red (DMZ, planta 0, 1, 2, 3 y dirección) tiene `nameserver 10.3.0.137` por DHCP y resuelve nombres internos y externos.
- `dns-reinicio.txt`: después de `pct reboot 202` dns01 vuelve con la .137 y BIND arranca solo.
- `dns-terraform-plan.txt`: `terraform plan` sin cambios.
- El playbook ejecutado dos veces da `changed=0` la segunda vez.

## Problemas

- **dns01 no cogía IP.** Después de reiniciar pve01, Kea arrancaba antes de que `eth0` estuviera lista, no abría el socket y no contestaba a nadie (`DHCPSRV_OPEN_SOCKET_FAIL`). Le he puesto a Kea que reintente abrir la interfaz (`service-sockets-max-retries: 60`, cada 5 segundos). Esto también afectaba a la actividad 4.
- **La primera vez dns01 coge una IP del pool**, porque arranca antes de que exista su reserva. Lo arregla la parte 4 del playbook reiniciándolo.
- **dns01 no podía instalar paquetes** porque su DNS (el que le da Kea) es él mismo y BIND todavía no estaba. Antes de instalar se pone 8.8.8.8 en `/etc/resolv.conf`, solo la primera vez.
- **La prueba de resolvedor abierto no se podía hacer desde el propio dns01**, porque BIND cuenta todas sus IPs como `localhost`. La hice desde dhcp01 con una IP falsa y una ruta temporal en dns01.
