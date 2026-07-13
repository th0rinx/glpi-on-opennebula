# Journal del build — GLPI 11 nested en OpenNebula

Bitácora real del armado, con las **dos iteraciones** y los **root-causes** que costaron
tiempo. Para el resumen limpio ver el [`README.md`](../README.md); la operación con
credenciales vive fuera del repo (RUNBOOK privado).

## Contexto

El objetivo era montar **GLPI 11** (ITSM/helpdesk open source) reutilizando un OpenNebula
7.2 que ya corría como VM de Hyper-V en Windows 11 — en vez de levantar otra VM dedicada
en el hipervisor de Windows. Meta: provisioning **100% por CLI**, sin tocar ningún wizard
gráfico de instalación.

## Iteración 1 — VM Hyper-V dedicada (descartada)

Primer approach: una VM Ubuntu dedicada directamente en Hyper-V (`glpi-lab`,
`192.168.222.20`), creada con scripts de PowerShell (`Create-GlpiVM.ps1` /
`Recreate-GlpiVM.ps1`).

Se abandonó a mitad de camino, por dos razones:

- El usuario del instalador de Ubuntu quedó **mal tipeado** (un typo en el nombre de la
  cuenta), lo que ensuciaba el acceso automatizado posterior y obligaba a rehacer la VM.
- Más de fondo: montar **otra** VM en Hyper-V duplicaba infraestructura y no aprovechaba
  el cloud que ya estaba armado. Si tenés un OpenNebula corriendo, la VM de GLPI debería
  vivir **adentro** de él, no al lado.

Decisión: **pivotear a nested** — GLPI como VM dentro de OpenNebula (KVM sobre la VM de
Hyper-V). Los scripts de PowerShell quedan en el otro repo como referencia del approach
descartado.

## Iteración 2 — nested en OpenNebula, 100% CLI (la que quedó)

Approach final, todo por CLI/SSH desde el frontend. Es lo que automatizan los 4 scripts
de este repo:

1. **Imagen** — `onemarketapp export` de la appliance Ubuntu 24.04 del Marketplace: baja
   el qcow2 oficial y crea imagen + template. → `01-create-template.sh`
2. **Template** — 2 vCPU / 4 GB / disco a 25 GB (one-context hace `growpart` al boot),
   NIC con IP fija, y `CONTEXT/SSH_PUBLIC_KEY = "$USER[SSH_PUBLIC_KEY]"`.
3. **Instancia + install** — instanciar, esperar `RUNNING` + SSH, copiar el hook de DNS
   y el instalador, y correr GLPI adentro. → `02-deploy-glpi.sh` + `glpi-install.sh`
4. **Publicar** — DNAT persistente con una unidad systemd: `frontend:8080 → VM:80`.
   → `03-portforward.sh`
5. **Validar** — chequeo end-to-end con `[OK]`/`[X]`. → `04-validate.sh`

Todo idempotente: cada script chequea si el recurso ya existe antes de crearlo, así que
se pueden re-correr sin romper nada.

## Root-causes que costaron tiempo

### 1 · El DNS de la vnet se murió (apt/wget colgados)

**Síntoma:** `wget: unable to resolve host` durante el install, o `apt-get update` colgado.

**Causa:** la VM tomaba como DNS el dnsmasq de la vnet (`172.16.100.1`), que dejó de
responder tras un ciclo suspend/restore del host Hyper-V. Y lo más traicionero: el
`ETH0_DNS` queda **congelado en el contexto** de la VM al momento de crearla — arreglar
la vnet *después* no arregla las VMs que ya existen.

**Fix (3 capas, las tres están en el repo):**
1. `DNS="1.1.1.1 8.8.8.8"` en la vnet (lo hace `01-create-template.sh`) → las VMs futuras
   nacen sanas.
2. Hook `/etc/one-context.d/loc-11-dns` (lo instala `02-deploy-glpi.sh`) → pisa el
   `resolv.conf` en cada boot/recontextualización.
3. En caliente: `printf "nameserver 1.1.1.1\n" > /etc/resolv.conf`.

### 2 · "syntax error, unexpected VARIABLE, expecting EOA" al instanciar

**Causa (gotcha de OpenNebula 7.x):** pegar una clave SSH **multilínea inline** dentro del
`CONTEXT` del template. El parser no la banca.

**Fix:** en el `CONTEXT` referenciar siempre `SSH_PUBLIC_KEY = "$USER[SSH_PUBLIC_KEY]"` y
poner las claves (una o varias) en el template del **usuario** (`oneuser update ... --append`),
que sí soporta valores multilínea.

### 3 · GLPI 11 no se instala como la 10

El docroot se movió a **`public/`** (obligatorio en 11.x): servir la raíz da 404/500.
Y la 11 pide **PHP-FPM** en vez de mod_php. Por eso el vhost del instalador apunta a
`/var/www/glpi/public` y habilita `proxy_fcgi`. Si venís de la 10, este es el cambio que
más rompe.

### 4 · Las VMs anidadas no sobreviven el suspend/restore del host

Los ciclos de suspensión de Windows dejan las VMs KVM anidadas en `poff`. Hay que
resumirlas a mano (`onevm resume glpi`) tras levantar el frontend; en ~1 min GLPI vuelve
solo (todos los servicios quedan `enabled`).

## Verificación E2E

- `php bin/console glpi:system:check_requirements` → todos los requisitos `[OK]`.
- HTTP 200 + **login real** (POST con CSRF → 302 al dashboard) desde el host Windows, a
  través del port-forward.
- **Reboot** de la VM: vuelve sola con IP, DNS y servicio GLPI operativos.

## Lecciones

- Si ya tenés un cloud, no montes otra VM al lado: metela **adentro**. Nested KVM sobre
  Hyper-V da aceleración real por hardware, no emulación.
- El estado **"congelado en el contexto"** (DNS, claves SSH) es lo que más confunde en
  OpenNebula: updatear el recurso padre no re-contextualiza las VMs vivas.
- **GLPI 11 ≠ GLPI 10** en el layout de despliegue: el docroot en `public/` es el detalle
  que más rompe si venís de la versión anterior.
