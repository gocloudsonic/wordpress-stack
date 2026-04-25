#!/usr/bin/env bash
#
# wordpress-stack — opinionated, fast WordPress stack installer
# https://github.com/gocloudsonic/wordpress-stack
#
# Stack:
#   - Nginx with FastCGI page cache
#   - PHP 8.3 + PHP-FPM + OPCache
#   - MariaDB (tuned)
#   - Redis (object cache)
#   - Varnish (optional, disabled by default)
#   - fail2ban + UFW + basic hardening
#   - Let's Encrypt via certbot
#
# Tested on: Ubuntu 22.04 LTS, Ubuntu 24.04 LTS
# Run as root.
#
# Usage:
#   sudo ./install.sh cloudsonic.dev
#

set -euo pipefail

# ---------- Config ----------
DOMAIN="${1:-}"
PHP_VERSION="8.3"
WP_DIR="/var/www/${DOMAIN}"
DB_NAME="$(echo "${DOMAIN}" | tr '.-' '__' | cut -c1-32)"
DB_USER="${DB_NAME}"
DB_PASS="$(openssl rand -base64 24 | tr -d '/+=' | cut -c1-24)"
ADMIN_EMAIL="admin@${DOMAIN}"
INSTALL_VARNISH="${INSTALL_VARNISH:-no}"  # set to "yes" to enable

# ---------- Helpers ----------
log()  { printf '\033[1;34m[*]\033[0m %s\n' "$*"; }
ok()   { printf '\033[1;32m[+]\033[0m %s\n' "$*"; }
warn() { printf '\033[1;33m[!]\033[0m %s\n' "$*"; }
die()  { printf '\033[1;31m[x]\033[0m %s\n' "$*" >&2; exit 1; }

[[ $EUID -eq 0 ]] || die "Run this as root."
[[ -n "$DOMAIN" ]] || die "Usage: $0 <domain>"

# ---------- System prep ----------
log "Updating system packages"
export DEBIAN_FRONTEND=noninteractive
apt-get update -qq
apt-get upgrade -y -qq

log "Installing base utilities"
apt-get install -y -qq \
  curl wget git unzip software-properties-common \
  ca-certificates gnupg lsb-release ufw fail2ban \
  certbot python3-certbot-nginx

# ---------- PHP ----------
log "Installing PHP ${PHP_VERSION} and extensions"
add-apt-repository -y ppa:ondrej/php >/dev/null 2>&1 || true
apt-get update -qq
apt-get install -y -qq \
  php${PHP_VERSION}-fpm \
  php${PHP_VERSION}-cli \
  php${PHP_VERSION}-mysql \
  php${PHP_VERSION}-curl \
  php${PHP_VERSION}-gd \
  php${PHP_VERSION}-mbstring \
  php${PHP_VERSION}-xml \
  php${PHP_VERSION}-zip \
  php${PHP_VERSION}-intl \
  php${PHP_VERSION}-bcmath \
  php${PHP_VERSION}-imagick \
  php${PHP_VERSION}-redis \
  php${PHP_VERSION}-opcache

log "Configuring PHP-FPM and OPCache"
cp config/php/www.conf /etc/php/${PHP_VERSION}/fpm/pool.d/www.conf
cp config/php/opcache.ini /etc/php/${PHP_VERSION}/fpm/conf.d/10-opcache.ini
cp config/php/custom.ini /etc/php/${PHP_VERSION}/fpm/conf.d/99-custom.ini
systemctl restart php${PHP_VERSION}-fpm

# ---------- MariaDB ----------
log "Installing MariaDB"
apt-get install -y -qq mariadb-server mariadb-client

log "Tuning MariaDB"
cp config/mariadb/99-wordpress.cnf /etc/mysql/mariadb.conf.d/99-wordpress.cnf
systemctl restart mariadb

log "Creating database for ${DOMAIN}"
mysql <<SQL
CREATE DATABASE IF NOT EXISTS \`${DB_NAME}\` CHARACTER SET utf8mb4 COLLATE utf8mb4_unicode_ci;
CREATE USER IF NOT EXISTS '${DB_USER}'@'localhost' IDENTIFIED BY '${DB_PASS}';
GRANT ALL PRIVILEGES ON \`${DB_NAME}\`.* TO '${DB_USER}'@'localhost';
FLUSH PRIVILEGES;
SQL

# ---------- Redis ----------
log "Installing Redis (object cache)"
apt-get install -y -qq redis-server
cp config/redis/override.conf /etc/redis/redis.conf.d/override.conf 2>/dev/null || \
  cp config/redis/redis.conf /etc/redis/redis.conf
systemctl enable --now redis-server
systemctl restart redis-server

# ---------- Nginx ----------
log "Installing Nginx"
apt-get install -y -qq nginx

log "Configuring Nginx with FastCGI cache"
mkdir -p /var/cache/nginx/fastcgi
chown -R www-data:www-data /var/cache/nginx
cp config/nginx/nginx.conf /etc/nginx/nginx.conf
cp config/nginx/fastcgi-cache.conf /etc/nginx/conf.d/fastcgi-cache.conf
sed "s/__DOMAIN__/${DOMAIN}/g; s|__WP_DIR__|${WP_DIR}|g; s/__PHP_VERSION__/${PHP_VERSION}/g" \
  config/nginx/wordpress-site.conf > /etc/nginx/sites-available/${DOMAIN}.conf
ln -sf /etc/nginx/sites-available/${DOMAIN}.conf /etc/nginx/sites-enabled/${DOMAIN}.conf
rm -f /etc/nginx/sites-enabled/default
nginx -t && systemctl reload nginx

# ---------- WordPress ----------
log "Installing wp-cli"
if ! command -v wp >/dev/null 2>&1; then
  curl -s -o /usr/local/bin/wp https://raw.githubusercontent.com/wp-cli/builds/gh-pages/phar/wp-cli.phar
  chmod +x /usr/local/bin/wp
fi

log "Downloading WordPress to ${WP_DIR}"
mkdir -p "${WP_DIR}"
chown -R www-data:www-data "${WP_DIR}"
sudo -u www-data wp core download --path="${WP_DIR}" --skip-content || true

log "Generating wp-config.php"
sudo -u www-data wp config create \
  --path="${WP_DIR}" \
  --dbname="${DB_NAME}" \
  --dbuser="${DB_USER}" \
  --dbpass="${DB_PASS}" \
  --dbhost="localhost" \
  --skip-check \
  --extra-php <<'PHP'
define('WP_CACHE', true);
define('WP_REDIS_HOST', '127.0.0.1');
define('WP_REDIS_PORT', 6379);
define('DISALLOW_FILE_EDIT', true);
define('AUTOMATIC_UPDATER_DISABLED', false);
define('WP_AUTO_UPDATE_CORE', 'minor');
PHP

# ---------- Varnish (optional) ----------
if [[ "${INSTALL_VARNISH}" == "yes" ]]; then
  log "Installing Varnish"
  apt-get install -y -qq varnish
  cp config/varnish/default.vcl /etc/varnish/default.vcl
  cp config/varnish/varnish.service /etc/systemd/system/varnish.service.d/override.conf 2>/dev/null || true
  systemctl daemon-reload
  systemctl restart varnish
  warn "Varnish installed on port 6081. Update Nginx to listen on 8080 and proxy through Varnish, or run them on different domains."
fi

# ---------- Firewall ----------
log "Configuring UFW firewall"
ufw --force reset >/dev/null
ufw default deny incoming
ufw default allow outgoing
ufw allow OpenSSH
ufw allow 'Nginx Full'
ufw --force enable

# ---------- fail2ban ----------
log "Configuring fail2ban with WordPress jails"
cp config/fail2ban/jail.local /etc/fail2ban/jail.local
cp config/fail2ban/wordpress.conf /etc/fail2ban/filter.d/wordpress.conf
systemctl restart fail2ban

# ---------- SSL ----------
log "Requesting Let's Encrypt certificate for ${DOMAIN}"
if certbot --nginx -d "${DOMAIN}" -d "www.${DOMAIN}" \
     --non-interactive --agree-tos -m "${ADMIN_EMAIL}" --redirect; then
  ok "TLS certificate installed"
else
  warn "Certbot failed — make sure DNS points to this server, then run: certbot --nginx -d ${DOMAIN}"
fi

# ---------- Done ----------
ok "Installation complete!"
cat <<SUMMARY

================================================================
  WordPress stack installed for: ${DOMAIN}
================================================================
  Document root:   ${WP_DIR}
  Database name:   ${DB_NAME}
  Database user:   ${DB_USER}
  Database pass:   ${DB_PASS}
  PHP version:     ${PHP_VERSION}

  Next steps:
    1. Visit https://${DOMAIN} to finish WordPress setup
    2. Install the "Redis Object Cache" plugin and click "Enable"
    3. Save these credentials somewhere safe (they are NOT stored)
================================================================