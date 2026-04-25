# wordpress-stack

An opinionated, production-tested installer for a fast WordPress hosting stack on Ubuntu.

## What you get

- **Nginx** with FastCGI page cache for anonymous traffic
- **PHP 8.3** with PHP-FPM and tuned OPCache
- **MariaDB** with sensible InnoDB tuning
- **Redis** as a persistent object cache (handles logged-in users, WooCommerce, etc.)
- **Varnish** (optional) for sites that need it
- **fail2ban** with WordPress-specific jails for `wp-login.php` and `xmlrpc.php` abuse
- **UFW** firewall locked down to SSH and HTTP/HTTPS
- **Let's Encrypt** TLS certificate via certbot, auto-renewing

## Why another WordPress stack script?

Most stack scripts you find online are either (a) outdated and still installing PHP 7.4, or (b) bundled with a hosting panel you don't want. This is a flat, readable bash script that you can fork and modify. Every config file is in `config/` and is heavily commented.

## Quick start

```bash
git clone https://github.com/YOUR_USERNAME/wordpress-stack.git
cd wordpress-stack
sudo ./install.sh example.com
```

Make sure `example.com` already points to your server's IP before running, or the Let's Encrypt step will fail (you can re-run it later).

## Requirements

- Ubuntu 22.04 LTS or 24.04 LTS, fresh install recommended
- Root access
- A domain name with DNS pointing to the server
- At least 2 GB RAM (1 GB works but you'll want to disable Varnish)

## Optional: enable Varnish

```bash
sudo INSTALL_VARNISH=yes ./install.sh example.com
```

Note: Varnish and Nginx FastCGI cache solve the same problem. Pick one — running both means you're caching the same content twice. FastCGI cache is simpler and the default here.

## After install

1. Visit `https://yourdomain.com` to complete WordPress setup
2. Install the **Redis Object Cache** plugin from the WordPress repo and click "Enable Object Cache"
3. Save the database credentials printed at the end of the install (they are not stored anywhere)

## Tuning

Default values target a 2-4 GB RAM VPS. For larger or smaller boxes, edit:

- `config/mariadb/99-wordpress.cnf` — `innodb_buffer_pool_size` is the big one
- `config/php/www.conf` — PHP-FPM pool sizing (`pm.max_children`)
- `config/nginx/fastcgi-cache.conf` — cache zone size and TTLs

## What this script doesn't do

- Multisite WordPress (PRs welcome)
- Multi-server setups (single-box only)
- Email — install Postfix separately and point it at a transactional provider
- Backups — see [my notes on Restic for WordPress](#) (link your guide if you publish one)

## Contributing

PRs welcome. Please test on a fresh Ubuntu VM before submitting.

## License

MIT