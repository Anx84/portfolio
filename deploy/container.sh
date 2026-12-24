#!/bin/bash
# Runs inside the container. Installs nginx and cloudflared, and a timer that
# copies the site from GitHub. Nothing from the repository is ever executed here.
set -euo pipefail
export DEBIAN_FRONTEND=noninteractive LC_ALL=C
REPO=https://github.com/Anx84/portfolio

apt-get update -q
apt-get install -yq --no-install-recommends ca-certificates curl git nginx unattended-upgrades
curl -fsSL https://pkg.cloudflare.com/cloudflare-main.gpg -o /usr/share/keyrings/cloudflare-main.gpg
echo 'deb [signed-by=/usr/share/keyrings/cloudflare-main.gpg] https://pkg.cloudflare.com/cloudflared any main' \
  > /etc/apt/sources.list.d/cloudflared.list
apt-get update -q
apt-get install -yq cloudflared

id portfolio >/dev/null 2>&1 || useradd --system --create-home --home-dir /srv/portfolio --shell /usr/sbin/nologin portfolio
chmod 755 /srv/portfolio
[ -d /srv/portfolio/repo/.git ] || runuser -u portfolio -- git clone -q --depth 1 --branch main "$REPO" /srv/portfolio/repo

cat > /etc/systemd/system/portfolio-sync.service <<'U'
[Unit]
Description=Copy the portfolio website from GitHub
After=network-online.target
Wants=network-online.target
[Service]
Type=oneshot
User=portfolio
WorkingDirectory=/srv/portfolio/repo
ExecStart=/usr/bin/git fetch -q --depth 1 origin main
ExecStart=/usr/bin/git reset -q --hard FETCH_HEAD
U
cat > /etc/systemd/system/portfolio-sync.timer <<'U'
[Unit]
Description=Check for a new version of the portfolio website
[Timer]
OnBootSec=1min
OnUnitActiveSec=5min
[Install]
WantedBy=timers.target
U

cat > /etc/nginx/sites-available/portfolio <<'N'
server {
    listen 80 default_server;
    server_name _;
    server_tokens off;
    root /srv/portfolio/repo/docs;
    index index.html;
    gzip on;
    gzip_types text/css application/javascript image/svg+xml;
    add_header X-Content-Type-Options nosniff;
    add_header Referrer-Policy strict-origin-when-cross-origin;
    add_header Cache-Control "public, max-age=300";
    location ~ /\. { return 404; }
    location / { try_files $uri $uri/ =404; }
}
N
ln -sf /etc/nginx/sites-available/portfolio /etc/nginx/sites-enabled/portfolio
rm -f /etc/nginx/sites-enabled/default
nginx -t
systemctl daemon-reload
systemctl enable -q nginx
systemctl restart nginx
systemctl enable -q --now portfolio-sync.timer
systemctl start portfolio-sync.service
grep -q 'Andrea Cravana' <<<"$(curl -fsS http://localhost/)" && echo "Site is being served."
