#!/bin/bash
# Paso 1 — En el FRONTEND de OpenNebula: exporta la appliance Ubuntu 24.04 del
# Marketplace y crea el template de la VM GLPI con IP fija y DNS sano.
# Uso:  sudo bash 01-create-template.sh [IP_VM] [NOMBRE_VNET]
set -euo pipefail

VM_IP=${1:-172.16.100.30}
VNET=${2:-vnet}
APP_NAME=${APP_NAME:-"Ubuntu 24.04"}
TPL_NAME=${TPL_NAME:-ubuntu2404-glpi}

one() { sudo -u oneadmin "$@"; }

echo "=== [1/4] DNS publico en la vnet (las VMs futuras lo heredan) ==="
TMP=$(mktemp)
echo 'DNS="1.1.1.1 8.8.8.8"' > "$TMP"
one onevnet update "$VNET" "$TMP" --append
rm -f "$TMP"

echo "=== [2/4] Exportando appliance '$APP_NAME' del Marketplace (descarga la imagen) ==="
if one oneimage show "$TPL_NAME" >/dev/null 2>&1; then
    echo "imagen '$TPL_NAME' ya existe, salteando export"
else
    APP_ID=$(one onemarketapp list --csv | grep -i "$APP_NAME" | grep -i ',img,' | head -1 | cut -d, -f1)
    [ -z "$APP_ID" ] && { echo "No encontre la appliance '$APP_NAME' en el marketplace"; exit 1; }
    one onemarketapp export "$APP_ID" "$TPL_NAME" --datastore default
    echo "esperando descarga de la imagen (estado rdy) ..."
    for i in $(seq 1 60); do
        ST=$(one oneimage show "$TPL_NAME" | sed -n 's/^STATE *: *//p')
        [ "$ST" = "rdy" ] && break
        sleep 10
    done
    echo "imagen: $ST"
fi

echo "=== [3/4] Template '$TPL_NAME' (2 vCPU / 4 GB / 25 GB / IP $VM_IP) ==="
# GOTCHA OpenNebula 7.x: NO poner claves SSH multilinea inline en CONTEXT —
# el parser revienta. Referenciar el template del usuario: $USER[SSH_PUBLIC_KEY]
TMP=$(mktemp)
cat > "$TMP" <<EOF
NAME = "$TPL_NAME"
CPU = "1"
VCPU = "2"
MEMORY = "4096"
HYPERVISOR = "kvm"
SCHED_REQUIREMENTS = "HYPERVISOR=kvm"
DISK = [ IMAGE = "$TPL_NAME", SIZE = "25600" ]
NIC = [ NETWORK = "$VNET", IP = "$VM_IP" ]
GRAPHICS = [ TYPE = "vnc", LISTEN = "0.0.0.0" ]
OS = [ ARCH = "x86_64" ]
CONTEXT = [
  NETWORK = "YES",
  SSH_PUBLIC_KEY = "\$USER[SSH_PUBLIC_KEY]" ]
EOF
if one onetemplate show "$TPL_NAME" >/dev/null 2>&1; then
    one onetemplate update "$TPL_NAME" "$TMP"
    echo "template actualizado"
else
    one onetemplate create "$TMP"
fi
rm -f "$TMP"

echo "=== [4/4] Listo ==="
echo "Siguiente: bash 02-deploy-glpi.sh $VM_IP"
