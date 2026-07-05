# 🛠️ GLPI 11 sobre OpenNebula — ITSM desplegado como VM en tu cloud privado

![GLPI](https://img.shields.io/badge/GLPI-11-9950A6)
![OpenNebula](https://img.shields.io/badge/OpenNebula-7.2-0DB4C4)
![Ubuntu](https://img.shields.io/badge/Ubuntu-24.04%20LTS-E95420?logo=ubuntu&logoColor=white)
![License: MIT](https://img.shields.io/badge/License-MIT-green.svg)

**[GLPI](https://glpi-project.org/) 11 (ITSM/inventario/helpdesk open source) desplegado 100% por CLI como VM dentro de OpenNebula: 4 scripts, ~15 minutos, cero clicks en consolas.**

Segunda parte de la serie: la primera fue montar el cloud privado — repo [`opennebula-hyperv-lab`](https://github.com/th0rinx/opennebula-hyperv-lab). Este repo funciona sobre ese lab **o sobre cualquier OpenNebula** con una red virtual NAT y el Marketplace habilitado.

```
OpenNebula (frontend + nodo KVM)
├── vnet 172.16.100.0/24 (NAT)
│   └── VM "glpi" — Ubuntu 24.04 (2 vCPU / 4 GB / 25 GB, IP fija .30)
│       ├── Apache 2.4  (docroot /var/www/glpi/public — requisito GLPI 11)
│       ├── PHP 8.3-FPM (tuning en 99-glpi.ini)
│       ├── MariaDB     (DB glpi, password autogenerada, timezones cargadas)
│       └── GLPI 11     (db:install por CLI, idioma es_AR, cron cada minuto)
└── glpi-portforward.service (frontend)  →  http://<IP-frontend>:8080/
```

## El stack GLPI, explicado

| Pieza | Decisión | Por qué |
|---|---|---|
| Base | VM Ubuntu 24.04 del **Marketplace** de OpenNebula | Imagen cloud con contextualización lista (IP fija y clave SSH entran solas por CONTEXT) |
| Web | Apache + **PHP-FPM** (no mod_php) | Recomendación de GLPI 11; el vhost apunta a `public/` — **obligatorio** en 11.x |
| DB | MariaDB local, password **autogenerada** (`openssl rand`) | Queda en `/root/glpi-db-pass.txt` de la VM, nunca en el repo |
| Instalación DB | `php bin/console db:install` (CLI, sin wizard web) | 100% desatendido y reproducible |
| Acceso externo | DNAT persistente vía **unidad systemd** | Sobrevive reinicios; `iptables` puro, sin dependencias |
| DNS | `DNS=` en la vnet + hook `one-context.d` de respaldo | El gotcha más traicionero del lab anidado (ver Troubleshooting) |

## Requisitos

- Un OpenNebula funcionando (si no tenés: [`opennebula-hyperv-lab`](https://github.com/th0rinx/opennebula-hyperv-lab), ~40 min).
- Capacidad libre: 1 punto de CPU (VCPU=2), 4 GB RAM, 25 GB datastore.
- El usuario `oneadmin` con `SSH_PUBLIC_KEY` en su template (miniONE lo deja listo).

## Paso a paso (4 comandos en el frontend)

Copiá el repo al frontend y ejecutá en orden:

```bash
# desde tu maquina:
scp -r scripts files <usuario>@<IP-frontend>:~/glpi-deploy/
ssh <usuario>@<IP-frontend>

# en el frontend:
cd ~/glpi-deploy/scripts
sudo bash 01-create-template.sh     # appliance del Marketplace + template con IP fija
sudo bash 02-deploy-glpi.sh         # instancia la VM + instala GLPI adentro (~10 min)
sudo bash 03-portforward.sh         # publica http://<IP-frontend>:8080/
sudo bash 04-validate.sh            # chequeo end-to-end con [OK]/[X]
```

Parámetros: todos aceptan `[IP_VM]` como primer argumento (default `172.16.100.30`); ver el encabezado de cada script.

## Resultado

- **GLPI web:** `http://<IP-frontend>:8080/` (desde el lab Hyper-V: `http://192.168.222.10:8080/`)
- **SSH a la VM:** `ssh -J <usuario>@<IP-frontend> root@172.16.100.30`
- **Password de la DB:** `/root/glpi-db-pass.txt` dentro de la VM

## 🔐 Hardening (hacelo en el primer login)

GLPI instala 4 cuentas con password = usuario. En el primer acceso (`glpi`/`glpi`):

1. **Administración → Usuarios** → cambiar la password de `glpi` (super-admin).
2. **Desactivar** las cuentas `tech`, `normal` y `post-only` (o cambiarles la password).
3. GLPI deja de mostrar el banner rojo de seguridad cuando terminás.

El instalador ya elimina `install/` y fuerza `session.cookie_httponly`.

## Operación diaria

| Qué | Cómo |
|---|---|
| La VM quedó `poff` tras reiniciar el host | `onevm resume glpi` — las VMs anidadas no sobreviven el suspend/restore de Hyper-V |
| 8080 no responde pero Sunstone sí | `sudo systemctl restart glpi-portforward` en el frontend |
| Logs de GLPI | `/var/www/glpi/files/_log/` + `/var/log/apache2/error.log` en la VM |
| Backup rápido | `mysqldump glpi` + `/var/www/glpi/files/` + `/var/www/glpi/config/` |

Más casos en [docs/TROUBLESHOOTING.md](docs/TROUBLESHOOTING.md). La bitácora del build real (con las 2 iteraciones y los root-causes) está en [docs/JOURNAL.md](docs/JOURNAL.md).

## Próximos pasos sugeridos

- [ ] HTTPS (self-signed o Let's Encrypt si lo exponés)
- [ ] GLPI Agent en tus máquinas → inventario automático
- [ ] LDAP para autenticación centralizada

## Licencia

MIT — PRs bienvenidos.

---

*Parte 2 de la serie "cloud privado en tu PC". Parte 1: [`opennebula-hyperv-lab`](https://github.com/th0rinx/opennebula-hyperv-lab).*
