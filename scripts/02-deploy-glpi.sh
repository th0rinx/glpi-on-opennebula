#!/bin/bash
# Paso 2 — En el FRONTEND: instancia la VM, espera SSH e instala GLPI adentro.
# Uso:  sudo bash 02-deploy-glpi.sh [IP_VM]
# Requiere: 01-create-template.sh ejecutado, y glpi-install.sh + ../files/loc-11-dns
#           en el mismo directorio (los copia a la VM).
set -euo pipefail

VM_IP=${1:-172.16.100.30}
TPL_NAME=${TPL_NAME:-ubuntu2404-glpi}
VM_NAME=${VM_NAME:-glpi}
HERE=$(cd "$(dirname "$0")" && pwd)

one() { sudo -u oneadmin "$@"; }
vssh() { sudo -u oneadmin ssh -o StrictHostKeyChecking=no -o UserKnownHostsFile=/dev/null "root@$VM_IP" "$@"; }
vscp() { sudo -u oneadmin scp -o StrictHostKeyChecking=no -o UserKnownHostsFile=/dev/null "$@"; }

echo "=== [1/4] Instanciando '$VM_NAME' desde '$TPL_NAME' ==="
if one onevm show "$VM_NAME" >/dev/null 2>&1; then
    echo "la VM '$VM_NAME' ya existe — continuo con la instalacion"
else
    one onetemplate instantiate "$TPL_NAME" --name "$VM_NAME"
fi

echo "=== [2/4] Esperando RUNNING + SSH en $VM_IP ==="
for i in $(seq 1 36); do
    ST=$(one onevm show "$VM_NAME" | sed -n 's/^LCM_STATE *: *//p')
    [ "$ST" = "RUNNING" ] && break
    sleep 5
done
echo "estado VM: $ST"
[ "$ST" = "RUNNING" ] || { echo "La VM no llego a RUNNING (¿capacidad? onevm show $VM_NAME)"; exit 1; }
for i in $(seq 1 36); do
    nc -z -w 2 "$VM_IP" 22 2>/dev/null && break
    sleep 5
done

echo "=== [3/4] Hook DNS + instalador dentro de la VM ==="
vscp "$HERE/../files/loc-11-dns" "root@$VM_IP:/etc/one-context.d/loc-11-dns"
vssh "chmod +x /etc/one-context.d/loc-11-dns && /etc/one-context.d/loc-11-dns"
vscp "$HERE/glpi-install.sh" "root@$VM_IP:/root/glpi-install.sh"

echo "=== [4/4] Instalando GLPI (5-10 min, log tambien en /root/glpi-install.log de la VM) ==="
vssh "bash /root/glpi-install.sh 2>&1 | tee /root/glpi-install.log"

echo ""
echo "GLPI desplegado. Probalo desde el frontend:  curl -sI http://$VM_IP/ | head -3"
echo "Siguiente: bash 03-portforward.sh $VM_IP   (para acceder desde fuera del frontend)"
