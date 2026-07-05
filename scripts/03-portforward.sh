#!/bin/bash
# Paso 3 — En el FRONTEND: publica GLPI hacia afuera con un DNAT persistente.
# Crea una unidad systemd que reenvia <IP-frontend>:8080 -> <VM_IP>:80.
# Uso:  sudo bash 03-portforward.sh [IP_VM] [PUERTO_EXTERNO]
set -euo pipefail

VM_IP=${1:-172.16.100.30}
EXT_PORT=${2:-8080}
# IP del frontend en su interfaz de salida (la que ve tu red/host)
FRONT_IP=${FRONT_IP:-$(ip -4 route get 1.1.1.1 | grep -oP 'src \K[0-9.]+')}

cat > /etc/systemd/system/glpi-portforward.service <<EOF
[Unit]
Description=Port-forward ${EXT_PORT} -> VM glpi (${VM_IP}:80)
After=network-online.target opennebula.service
Wants=network-online.target

[Service]
Type=oneshot
RemainAfterExit=yes
ExecStart=/usr/sbin/iptables -t nat -A PREROUTING -d ${FRONT_IP} -p tcp --dport ${EXT_PORT} -j DNAT --to-destination ${VM_IP}:80
ExecStart=/usr/sbin/iptables -A FORWARD -p tcp -d ${VM_IP} --dport 80 -j ACCEPT
ExecStop=/usr/sbin/iptables -t nat -D PREROUTING -d ${FRONT_IP} -p tcp --dport ${EXT_PORT} -j DNAT --to-destination ${VM_IP}:80
ExecStop=/usr/sbin/iptables -D FORWARD -p tcp -d ${VM_IP} --dport 80 -j ACCEPT

[Install]
WantedBy=multi-user.target
EOF

systemctl daemon-reload
systemctl enable --now glpi-portforward.service
systemctl status glpi-portforward.service --no-pager -l | head -5

echo ""
echo "GLPI accesible en:  http://${FRONT_IP}:${EXT_PORT}/"
echo "(para mas puertos, clonar las lineas ExecStart/ExecStop de la unidad)"
