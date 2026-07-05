#!/bin/bash
# Instala GLPI 11 sobre Apache + PHP 8.3-FPM + MariaDB (Ubuntu 24.04)
# Se ejecuta DENTRO de la VM destino (lo copia y lanza 02-deploy-glpi.sh).
# Pensado para correr una vez en VM limpia.
set -euo pipefail
export DEBIAN_FRONTEND=noninteractive

GLPI_VER=${GLPI_VER:-11.0.8}
log() { echo "=== $* ==="; }

log "1/8 apt: Apache + PHP 8.3 + MariaDB"
apt-get update -q
apt-get install -yq apache2 mariadb-server wget \
  php8.3-fpm php8.3-cli php8.3-mysql php8.3-curl php8.3-gd php8.3-intl \
  php8.3-bz2 php8.3-zip php8.3-mbstring php8.3-xml php8.3-bcmath \
  php8.3-ldap php-apcu

log "2/8 MariaDB: DB glpi + usuario + timezones"
DBPASS=$(openssl rand -hex 12)
mysql -e "CREATE DATABASE IF NOT EXISTS glpi CHARACTER SET utf8mb4 COLLATE utf8mb4_unicode_ci;"
mysql -e "CREATE USER IF NOT EXISTS 'glpi'@'localhost' IDENTIFIED BY '${DBPASS}';"
mysql -e "ALTER USER 'glpi'@'localhost' IDENTIFIED BY '${DBPASS}';"
mysql -e "GRANT ALL PRIVILEGES ON glpi.* TO 'glpi'@'localhost';"
mysql_tzinfo_to_sql /usr/share/zoneinfo 2>/dev/null | mysql mysql
mysql -e "GRANT SELECT ON mysql.time_zone_name TO 'glpi'@'localhost'; FLUSH PRIVILEGES;"
echo "${DBPASS}" > /root/glpi-db-pass.txt && chmod 600 /root/glpi-db-pass.txt

log "3/8 Descargar GLPI ${GLPI_VER}"
cd /tmp
wget -q "https://github.com/glpi-project/glpi/releases/download/${GLPI_VER}/glpi-${GLPI_VER}.tgz"
tar xzf "glpi-${GLPI_VER}.tgz" -C /var/www/
chown -R www-data:www-data /var/www/glpi

log "4/8 Vhost Apache (docroot public/ — requisito GLPI 11)"
a2enmod -q rewrite proxy_fcgi setenvif > /dev/null
a2enconf -q php8.3-fpm > /dev/null
cat > /etc/apache2/sites-available/glpi.conf <<'EOF'
<VirtualHost *:80>
    ServerName glpi-lab
    DocumentRoot /var/www/glpi/public
    <Directory /var/www/glpi/public>
        Require all granted
        RewriteEngine On
        RewriteCond %{HTTP:Authorization} ^(.+)$
        RewriteRule .* - [E=HTTP_AUTHORIZATION:%{HTTP:Authorization}]
        RewriteCond %{REQUEST_FILENAME} !-f
        RewriteRule ^(.*)$ index.php [QSA,L]
    </Directory>
</VirtualHost>
EOF
a2dissite -q 000-default > /dev/null
a2ensite -q glpi > /dev/null

log "5/8 PHP tuning"
cat > /etc/php/8.3/fpm/conf.d/99-glpi.ini <<'EOF'
session.cookie_httponly = on
upload_max_filesize = 64M
post_max_size = 64M
memory_limit = 256M
EOF
systemctl restart php8.3-fpm apache2

log "6/8 Instalar DB de GLPI por CLI (tarda ~1-2 min)"
cd /var/www/glpi
sudo -u www-data php bin/console db:install \
  --db-host=localhost --db-name=glpi --db-user=glpi --db-password="${DBPASS}" \
  --default-language=es_AR --no-interaction --force

log "7/8 Post-install: cron + quitar install/"
echo "* * * * * www-data php /var/www/glpi/front/cron.php" > /etc/cron.d/glpi
rm -rf /var/www/glpi/install

log "8/8 Chequeo de requisitos"
sudo -u www-data php bin/console glpi:system:check_requirements || true

echo "INSTALACION_OK — password DB en /root/glpi-db-pass.txt"
echo "Login inicial: glpi/glpi — CAMBIALO en el primer acceso (ver README, seccion Hardening)"
