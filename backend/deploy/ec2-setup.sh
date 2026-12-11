#!/usr/bin/env bash
# Set up (or update) the Movezy API on an Ubuntu 24.04 EC2 instance.
# Run as the `ubuntu` user. Safe to re-run: a second run only pulls `main`,
# rebuilds and reloads.
#
#   bash ec2-setup.sh            # install / update, HTTP on port 80
#   bash ec2-setup.sh api.example.com   # also set server_name and get a
#                                       # Let's Encrypt certificate (DNS must
#                                       # already point at this box)
#
# The .env is NOT created here: copy it to $APP_DIR/.env (mode 600) before the
# first run. See DEPLOYMENT.md for the required keys.
set -euo pipefail

REPO=https://github.com/ronak-mariox/moviez_backend-.git
APP_DIR=/var/www/movezy
APP_NAME=movezy-api
PORT=9050
DOMAIN="${1:-}"

# --- System packages (first run only) ---------------------------------------
if ! command -v node >/dev/null || ! command -v nginx >/dev/null; then
  sudo apt-get update
  sudo DEBIAN_FRONTEND=noninteractive apt-get -y upgrade
  curl -fsSL https://deb.nodesource.com/setup_22.x | sudo -E bash -
  sudo DEBIAN_FRONTEND=noninteractive apt-get install -y \
    nodejs nginx redis-server git certbot python3-certbot-nginx
  sudo systemctl enable --now redis-server nginx
  sudo npm install -g pm2
fi

# 2 GB swap so `tsc` doesn't run out of memory on small instances.
if ! swapon --show | grep -q /swapfile; then
  sudo fallocate -l 2G /swapfile
  sudo chmod 600 /swapfile
  sudo mkswap /swapfile
  sudo swapon /swapfile
  echo '/swapfile none swap sw 0 0' | sudo tee -a /etc/fstab >/dev/null
fi

# --- Code --------------------------------------------------------------------
# Two ways to get the code here:
#  - git: clone/pull $REPO (needs repo access on this box)
#  - upload: copy the code into $APP_DIR yourself (scp + tar) and run with
#    SOURCE=upload, or just run it in a folder that has no .git
sudo mkdir -p "$APP_DIR"
sudo chown ubuntu:ubuntu "$APP_DIR"
SOURCE="${SOURCE:-}"
if [ -z "$SOURCE" ]; then
  if [ -d "$APP_DIR/.git" ] || [ ! -f "$APP_DIR/package.json" ]; then SOURCE=git; else SOURCE=upload; fi
fi
cd "$APP_DIR"
if [ "$SOURCE" = git ]; then
  if [ ! -d "$APP_DIR/.git" ]; then
    git clone "$REPO" "$APP_DIR"
  fi
  git fetch origin main
  git checkout main
  git pull --ff-only origin main
else
  echo "Using uploaded code in $APP_DIR (no git pull)."
fi

if [ ! -f .env ]; then
  echo "Missing $APP_DIR/.env - copy it here (chmod 600) and re-run." >&2
  exit 1
fi
chmod 600 .env

npm ci
npm run build

# --- nginx -------------------------------------------------------------------
# WebSocket upgrade headers are required: Socket.io shares the API port and
# silently falls back to long-polling without them.
sudo tee /etc/nginx/sites-available/movezy >/dev/null <<NGINX
server {
    listen 80 default_server;
    listen [::]:80 default_server;
    server_name ${DOMAIN:-_};

    client_max_body_size 25M;   # KYC uploads

    location / {
        proxy_pass http://127.0.0.1:${PORT};
        proxy_http_version 1.1;
        proxy_set_header Upgrade \$http_upgrade;
        proxy_set_header Connection "upgrade";
        proxy_set_header Host \$host;
        proxy_set_header X-Real-IP \$remote_addr;
        proxy_set_header X-Forwarded-For \$proxy_add_x_forwarded_for;
        proxy_set_header X-Forwarded-Proto \$scheme;
        proxy_read_timeout 120s;
    }
}
NGINX
sudo ln -sf /etc/nginx/sites-available/movezy /etc/nginx/sites-enabled/movezy
sudo rm -f /etc/nginx/sites-enabled/default
sudo nginx -t
sudo systemctl reload nginx

# --- pm2 ---------------------------------------------------------------------
if pm2 describe "$APP_NAME" >/dev/null 2>&1; then
  pm2 reload "$APP_NAME" --update-env
else
  pm2 start dist/server.js --name "$APP_NAME" --time
fi
pm2 save
# Start on boot (no-op when the unit already exists).
if ! systemctl is-enabled pm2-ubuntu >/dev/null 2>&1; then
  sudo env PATH="$PATH:/usr/bin" pm2 startup systemd -u ubuntu --hp /home/ubuntu >/dev/null
  pm2 save
fi
pm2 describe pm2-logrotate >/dev/null 2>&1 || pm2 install pm2-logrotate

# --- TLS (only when a domain is given) ---------------------------------------
if [ -n "$DOMAIN" ]; then
  sudo certbot --nginx -d "$DOMAIN" --non-interactive --agree-tos \
    --register-unsafely-without-email --redirect
fi

sleep 3
curl -fsS "http://127.0.0.1:${PORT}/health" && echo
if [ -d .git ]; then echo "Done: $(git log -1 --format='%h %s')"; else echo "Done (uploaded code)."; fi
