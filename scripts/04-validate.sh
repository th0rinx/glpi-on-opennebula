#!/bin/bash
# Paso 4 — En el FRONTEND: validacion end-to-end del deploy de GLPI.
# Uso:  sudo bash 04-validate.sh [IP_VM] [PUERTO_EXTERNO]
set -uo pipefail

VM_IP=${1:-172.16.100.30}
EXT_PORT=${2:-8080}
FRONT_IP=${FRONT_IP:-$(ip -4 route get 1.1.1.1 | grep -oP 'src \K[0-9.]+')}
FAIL=0

vssh() { sudo -u oneadmin ssh -o BatchMode=yes -o StrictHostKeyChecking=no -o UserKnownHostsFile=/dev/null "root@$VM_IP" "$@" 2>/dev/null; }
check() { if [ "$2" = "0" ]; then echo "  [OK] $1"; else echo "  [X]  $1"; FAIL=1; fi }

echo "=== Validando GLPI en $VM_IP ==="

ST=$(sudo -u oneadmin onevm list --csv 2>/dev/null | grep ",glpi," | grep -c "runn"); check "VM glpi RUNNING" $([ "$ST" -ge 1 ]; echo $?)

SVC=$(vssh "systemctl is-active apache2 php8.3-fpm mariadb | grep -c active")
check "Servicios en la VM (apache2/php-fpm/mariadb)" $([ "${SVC:-0}" = "3" ]; echo $?)

CODE=$(curl -s -o /dev/null -w '%{http_code}' -m 8 "http://$VM_IP/")
check "GLPI HTTP directo (VM:80) -> $CODE" $([ "$CODE" = "200" ] || [ "$CODE" = "302" ]; echo $?)

TITLE=$(curl -sL -m 8 "http://$VM_IP/" | grep -oE '<title>[^<]*</title>' | head -1)
check "Pagina de login GLPI ($TITLE)" $(echo "$TITLE" | grep -qi glpi; echo $?)

PF=$(systemctl is-active glpi-portforward 2>/dev/null)
check "Unidad glpi-portforward activa" $([ "$PF" = "active" ]; echo $?)

CODE2=$(curl -s -o /dev/null -w '%{http_code}' -m 8 "http://$FRONT_IP:$EXT_PORT/")
check "GLPI via port-forward ($FRONT_IP:$EXT_PORT) -> $CODE2" $([ "$CODE2" = "200" ] || [ "$CODE2" = "302" ]; echo $?)

REQ=$(vssh "cd /var/www/glpi && sudo -u www-data php bin/console glpi:system:check_requirements 2>/dev/null | grep -ciE 'ko|error'")
check "Requisitos GLPI sin errores" $([ "${REQ:-1}" = "0" ]; echo $?)

echo ""
if [ "$FAIL" = "0" ]; then
    echo "TODO OK — GLPI operativo. Login inicial: glpi/glpi (cambialo ya — ver README/Hardening)."
else
    echo "Hay chequeos fallidos — ver docs/TROUBLESHOOTING.md"
fi
exit $FAIL
