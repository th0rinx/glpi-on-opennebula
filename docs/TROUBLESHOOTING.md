# Troubleshooting — GLPI sobre OpenNebula

## La VM no resuelve DNS (apt/wget cuelgan) — el gotcha #1 del lab anidado

**Síntoma:** `wget: unable to resolve host` durante la instalación, o `apt-get update` colgado.

**Causa:** la VM toma como DNS el dnsmasq de la vnet (`172.16.100.1`), que puede no responder — especialmente después de un suspend/restore del host Hyper-V. Peor: el `ETH0_DNS` queda **congelado en el contexto** de la VM al momento de crearla; arreglar la vnet después no arregla las VMs existentes.

**Fix en 3 capas (las 3 están en este repo):**
1. `DNS="1.1.1.1 8.8.8.8"` en la vnet (lo hace `01-create-template.sh`) → VMs futuras nacen sanas.
2. Hook `/etc/one-context.d/loc-11-dns` (lo instala `02-deploy-glpi.sh`) → pisa el resolv.conf en cada boot.
3. En caliente: `printf "nameserver 1.1.1.1\n" > /etc/resolv.conf`.

## Error al instanciar: "syntax error, unexpected VARIABLE, expecting EOA"

**Causa (gotcha de OpenNebula 7.x):** una clave SSH **multilínea** pegada inline en el `CONTEXT` del template. El parser no la banca.

**Fix:** en el CONTEXT referenciar siempre `SSH_PUBLIC_KEY = "$USER[SSH_PUBLIC_KEY]"` y poner las claves (una o varias) en el template del **usuario**: `oneuser update oneadmin --append` con `SSH_PUBLIC_KEY="clave1\nclave2"`.

## La VM queda en `pend` y no arranca

CPU/RAM insuficiente: en OpenNebula la CPU asignada es **reserva dura**. Liberá capacidad (`onevm poweroff <otras>`) o revisá `onevm show glpi | grep -A3 SCHED_MESSAGE`.

## GLPI carga sin estilos o da 500

- `systemctl status php8.3-fpm apache2` en la VM.
- Verificá que el vhost apunte a `/var/www/glpi/public` (GLPI 11 **no** funciona sirviendo la raíz — es el cambio más importante vs GLPI 10).
- Logs: `/var/log/apache2/error.log` y `/var/www/glpi/files/_log/php-errors.log`.

## `http://<frontend>:8080` no responde pero GLPI sí responde en la VM

```bash
systemctl status glpi-portforward      # en el frontend
sudo systemctl restart glpi-portforward
```

Si la IP del frontend cambió, regenerá la unidad: `sudo bash 03-portforward.sh` (autodetecta la IP de salida).

## La VM quedó `poff` después de reiniciar el host Windows

Comportamiento esperado en el lab Hyper-V: el suspend/restore del host no preserva las VMs KVM anidadas. `onevm resume glpi` y en ~1 min GLPI vuelve solo (todos los servicios tienen `enabled`).

## El wizard web de instalación aparece igual

No debería: el instalador usa `db:install` por CLI y borra `install/`. Si lo ves, la instalación anterior falló a medias — revisá `/root/glpi-install.log` en la VM y re-ejecutá `bash /root/glpi-install.sh` (en VM limpia).
