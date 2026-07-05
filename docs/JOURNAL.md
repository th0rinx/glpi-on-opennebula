# Lab: GLPI 11 anidado en OpenNebula sobre Hyper-V

> Informe publicable — sin credenciales. Operación y secretos en `RUNBOOK.md` (privado).

## Objetivo

Montar un laboratorio local de **GLPI 11** (ITSM/helpdesk open source) reutilizando
un lab OpenNebula 7.2 existente que corre como VM de Hyper-V en Windows 11, en vez
de crear otra VM dedicada en el hipervisor de Windows. Resultado: una VM Ubuntu
anidada (KVM dentro de Hyper-V) provisionada 100% por CLI, sin tocar ninguna
consola gráfica de instalación.

## Por qué GLPI 11

Al momento del lab (jul 2026) la rama estable es **11.0.x** (última: 11.0.8,
2026-06-24, security release con 16 CVEs). Novedades relevantes frente a 10.x:

- **Custom assets nativos** (fusión de los plugins Generic Object + Fields al core).
- **Editor de formularios integrado** (ex plugin Formcreator).
- **2FA nativo**, configurable global/por perfil/por usuario.
- **Webhooks** para integraciones salientes.
- Nuevo portal self-service y UI renovada.
- Cambio de arquitectura: **docroot en `public/`** (el vhost debe apuntar ahí).

Requisitos 11.x: PHP ≥ 8.2, MariaDB ≥ 10.6 / MySQL ≥ 8.0. Ubuntu 24.04 LTS los
cubre de fábrica (PHP 8.3, MariaDB 10.11).

## Arquitectura

```
Windows 11 + Hyper-V
 └─ VM Ubuntu 24.04 (frontend OpenNebula 7.2 + KVM, nested virt)
     └─ VM "glpi" — Ubuntu 24.04 (appliance del marketplace)
         2 vCPU · 4 GB RAM · 25 GB disco · IP fija en la vnet NAT del lab
         Apache 2.4 + PHP 8.3-FPM + MariaDB 10.11 + GLPI 11.0.8
```

El acceso web desde el host Windows se resuelve con un **DNAT persistente**
(unidad systemd con reglas iptables) en el frontend OpenNebula:
`<IP-frontend>:8080 → <IP-vm-glpi>:80`.

## Provisioning (todo por CLI)

1. **Imagen**: `onemarketapp export <id-ubuntu-24.04> --datastore default` —
   baja el qcow2 oficial y crea imagen + template.
2. **Template**: reescrito con `onetemplate update`: 2 vCPU, 4 GB, `DISK/SIZE`
   ampliado a 25 GB (one-context hace growpart al boot), `NIC` con IP fija, y
   contexto con `SSH_PUBLIC_KEY="$USER[SSH_PUBLIC_KEY]"`.
3. **Clave SSH**: agregada al atributo `SSH_PUBLIC_KEY` del usuario de
   OpenNebula (`oneuser update --append`) — el contexto la inyecta como
   `root` en cada VM nueva.
4. **Instanciación**: `onetemplate instantiate` → VM `runn` con SSH root en ~1 min.
5. **Stack**: script bash idempotente (apt LAMP + extensiones PHP requeridas,
   DB + usuario + timezones de MariaDB, tarball oficial de GLPI, vhost con
   docroot `public/`, tuning PHP) y la parte clave: **instalación de la base
   por CLI** con `php bin/console db:install`, sin wizard web. Post-install:
   cron de GLPI, `install/` eliminado, cuentas default endurecidas.

## Problemas encontrados (y fixes)

1. **DNS de la vnet muerto**: el dnsmasq del NAT interno dejó de responder tras
   un ciclo suspend/restore de Hyper-V. Fix en 3 capas: DNS públicos en el
   atributo `DNS` de la vnet (VMs futuras), hook en `/etc/one-context.d/` que
   pisa `resolv.conf` en cada boot (la VM ya tenía el DNS viejo congelado en su
   contexto), y fix en caliente.
2. **Parser de contexto vs claves multilínea**: poner una segunda clave pública
   inline (multilínea) dentro de `CONTEXT/SSH_PUBLIC_KEY` del template rompe la
   instanciación (`syntax error, unexpected VARIABLE, expecting EOA`). El lugar
   correcto para múltiples claves es el template del **usuario**, que sí soporta
   valores multilínea.
3. **VMs anidadas tras suspend/restore**: los ciclos de suspensión del host
   Windows dejan las VMs anidadas en `poff` — hay que resumirlas a mano tras
   levantar el frontend.

## Verificación

- `php bin/console glpi:system:check_requirements`: todos los requisitos `[OK]`.
- HTTP 200 + login real (POST con CSRF → 302 al dashboard) desde el host Windows.
- Reboot de la VM: vuelve sola con IP, DNS y servicio GLPI operativos.

## Posibles siguientes pasos

HTTPS self-signed, inventario con GLPI Agent nativo, autenticación LDAP,
y probar el editor de formularios + webhooks de la 11.
