# wordpress-stack

A WordPress hosting stack installer for Ubuntu 24.04. One script, one server, one fast WordPress site.

Maintained by [@gocloudsonic](https://github.com/gocloudsonic).

## What it installs

**Web tier**
- Nginx with FastCGI page cache
- PHP 8.3 with PHP-FPM, OPCache (file-cache enabled, `opcache.jit=tracing`), and tuned realpath cache
- ImageMagick with hardened `policy.xml` (the Ubuntu default has known CVE workarounds disabled)

**Data tier**
- MariaDB with InnoDB buffer pool tuning
- Redis as a persistent object cache for logged-in traffic, WooCommerce carts, and admin pages

**Operations**
- wp-cli for all WordPress management (install, plugins, users, updates)
- WordPress's pseudo-cron disabled, replaced with a real system cron calling `wp cron event run --due-now`
- Logrotate configs for Nginx, PHP-FPM, and MariaDB
- Unattended security upgrades enabled
- Automated MariaDB backups via `mariadb-dump` on a daily cron, kept for 14 days

**Security**
- CrowdSec for intrusion detection and IP reputation (modern fail2ban replacement with crowd-sourced blocklists)
- CrowdSec bouncer for Nginx, plus WordPress-specific scenarios for `wp-login.php` and `xmlrpc.php` brute force
- UFW firewall locked to SSH and HTTP/HTTPS only
- Let's Encrypt certificate via certbot, with auto-renewal cron

**Optional (off by default)**
- Varnish — only enable if you understand it overlaps with FastCGI cache
- ModSecurity + OWASP CRS — heavier WAF for sites that need it

## Why this exists

Most WordPress installer scripts on GitHub are either tied to a hosting panel or were written for PHP 7.4 and never updated. This is a flat bash script with config files you can read, fork, and modify. No panels, no agents, no phoning home.

## Quick start

```bash
git clone https://github.com/gocloudsonic/wordpress-stack.git
cd wordpress-stack
sudo ./install.sh example.com
```

Point DNS at the server first, or the Let's Encrypt step will fail (you can re-run certbot later if it does).

## Requirements

- Ubuntu 24.04 LTS, fresh install (also works on 22.04)
- Root access
- A domain with DNS pointing to the server
- 2 GB RAM minimum, 4 GB recommended (especially with Varnish or ModSecurity)
- 20 GB disk minimum

## What you get at the end

The script prints database credentials and next steps. You then:

1. Visit `https://yourdomain.com` to run WordPress's web installer
2. Install the **Redis Object Cache** plugin from the WordPress repo and click "Enable Object Cache"
3. Install the **Nginx Helper** plugin to purge FastCGI cache automatically when you publish posts
4. Save the database credentials — they're not stored anywhere after install

## Email

The script does not configure outbound email. WordPress needs working email for password resets, comment notifications, etc. Two reasonable options:

- **msmtp** with a transactional provider (Postmark, SES, Mailgun) — lightweight, no MTA running
- **Postfix relay** to the same — heavier but more flexible

Set this up before going to production. WordPress sites that can't send mail are broken sites.

## Backups

The script sets up local database dumps to `/var/backups/mariadb/` daily, retained 14 days. **Local backups are not real backups.** You need to also push these (and `/var/www/`) offsite. Restic to S3-compatible storage (Backblaze B2, Wasabi, Cloudflare R2) is a good pairing.

## Tuning

Defaults target a 2-4 GB RAM VPS. For different sizes, edit:

- `config/mariadb/99-wordpress.cnf` — `innodb_buffer_pool_size` (set to ~50% of RAM on a dedicated DB server, ~25% on a shared box)
- `config/php/www.conf` — `pm.max_children` (rough formula: available RAM ÷ average PHP process size in MB)
- `config/nginx/fastcgi-cache.conf` — cache zone size and TTLs
- `config/php/opcache.ini` — `opcache.memory_consumption` if you have many WordPress plugins

## What this script does NOT do

- WordPress Multisite
- Multi-server setups (load balancers, separate DB hosts)
- Outbound email configuration
- Offsite backups
- Staging/production environments
- WordPress installation itself — you still run the web installer at the end

If you need any of these, this script is a starting point, not a finished product.

## CrowdSec vs fail2ban

This stack uses CrowdSec instead of fail2ban. Reasons:

- Modern detection engine, actively developed
- Crowd-sourced blocklist — IPs attacking other CrowdSec users get blocked on your server before they hit you
- Better log parsing (handles JSON logs natively)
- The Nginx bouncer blocks at the web server, not just at the firewall

fail2ban still works fine and is widely understood. If you'd rather use it, swap the `crowdsec` install block for `fail2ban` and use the jail configs in `config/fail2ban/` (kept in the repo for reference).

## Contributing

PRs welcome. Test on a fresh Ubuntu 24.04 VM before submitting.

## License

MIT