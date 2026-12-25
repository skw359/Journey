# Journey Getting Started

Journey is designed to run on your own Linux server.

You should have:

- sudo/root access on the server
- basic Linux command line familiarity
- enough context to troubleshoot your own deployment

Journey is not a drag-and-drop hosted service. If you are not comfortable with basic Linux system administration, stop here and learn that first.

## Pick a Server OS

Recommended:

- Ubuntu 24.04 LTS (released April 25, 2024)
- Other Ubuntu-based distributions can work, but adapt commands as needed.

## Requirements

- A Linux server (VPS, Raspberry Pi, etc.)
- A domain name pointed at that server
- TLS certificate support (required for full pairing/mobile workflows)
- PostgreSQL (16+)
- Node.js 20.19+ or 22.12+
- npm
- Git
- A reverse proxy (Nginx recommended)
- A process manager (pm2 recommended, but systemd works too)
- ffmpeg (optional, enables video uploads)

## 1. Prepare the Server

Update packages and install dependencies:

```bash
sudo apt update && sudo apt upgrade -y
sudo apt install -y git nginx postgresql postgresql-contrib curl ca-certificates ffmpeg
```

`ffmpeg` converts uploaded videos (e.g. iPhone `.MOV`) into MP4s every browser can play. Without it Journey still runs, but video uploads are rejected. On Windows, install it with `winget install Gyan.FFmpeg` (that build includes the `zscale` filter used for HDR) and restart the terminal so `ffmpeg` is on `PATH`.

Install Node.js 22 system-wide. Ubuntu 24.04's own `nodejs` package is version 18, which is too old, so use the NodeSource one:

```bash
curl -fsSL https://deb.nodesource.com/setup_22.x | sudo -E bash -
sudo apt install -y nodejs
node -v
```

This puts Node at `/usr/bin/node`, where the systemd service in step 7 expects it. A Node installed with nvm lives in your home folder, and the service can't use it. Other ways to install: https://nodejs.org/en/download

## 2. Create App Directory

The first step in this process is to create the folder where Journey will live and then move ourselves into that newly created folder. Below is an example of how to perform this operation.

```bash
sudo mkdir -p /var/www/journey
sudo chown -R $USER:$USER /var/www/journey
cd /var/www/journey
```

## 3. Download Project Files

If using git:

```bash
git clone <REPO_URL> .
```

Install dependencies:

```bash
npm install
cd client && npm install
cd ..
```

## 4. Configure PostgreSQL

Journey uses PostgreSQL as the primary database, though you can adapt to your needs.

Create a database user and database:

```bash
sudo -u postgres psql
```

Then in `psql`:

```sql
CREATE USER journey_user WITH PASSWORD 'CHANGE_ME_STRONG_PASSWORD';
CREATE DATABASE journey_db OWNER journey_user;
GRANT ALL PRIVILEGES ON DATABASE journey_db TO journey_user;
\q
```

## 5. Configure Environment

Create `.env` in `/var/www/journey`:

```env
DATABASE_URL=postgres://journey_user:CHANGE_ME_STRONG_PASSWORD@127.0.0.1:5432/journey_db
SESSION_SECRET=REPLACE_WITH_A_LONG_RANDOM_SECRET
PUBLIC_URL=https://journey.example.com
# GEOCODE_BASE_URL=https://geocoder.example.com
PORT=3003
MIN_ROUTE_MILES=0.25
```

Important:

- `PUBLIC_URL` should be your final HTTPS domain (not HTTP, not localhost). Pairing QR codes, invite links and share links use it.
- `SESSION_SECRET` must be a long random value; the server refuses to start without it when `NODE_ENV=production`. Generate one with `node -e "console.log(require('crypto').randomBytes(48).toString('base64url'))"`.
- Journey trusts one reverse proxy in front of it (the nginx below) for the client address and HTTPS. If it faces the internet directly, add `TRUST_PROXY=false`.
- `GEOCODE_BASE_URL` is optional: the address of your own reverse geocoder, used for city and place names. Uncomment it only if you run one; without it, geocoding is off.
- `DATABASE_URL` is the only way to choose the database; changing it needs a restart.

### Frontend environment

The frontend has its own environment file. Copy the template:

```bash
cp client/.env.example client/.env
```

No frontend variables are required today. The maps draw
[OpenFreeMap](https://openfreemap.org) vector tiles, which are free and need
no key.

Important:

- Vite inlines `VITE_`-prefixed variables at build time, so anything you add to
  `client/.env` later needs another `npm run build`.
- Values in `client/.env` ship inside the frontend bundle and are readable by
  anyone who loads your site. Keep real secrets in the root `.env` above instead.
- OpenFreeMap, OpenMapTiles and OpenStreetMap attribution must stay visible on
  the maps (the ⓘ button in the corner of each map).

## 6. Build and Test Manually

Now it's time to put everything together and build the frontend. We use this command in the project directory (output will be in /client/dist/)

```bash
npm run build
```

To start the server:

```bash
npm start
```

Verify locally:

```bash
curl http://127.0.0.1:3003/ping
```

Expected response:

```text
pong
```

Stop the process (Ctrl+C) and continue.

## 7. Run Journey as a Service (systemd)

Create `/etc/systemd/system/journey.service`:

```ini
[Unit]
Description=Journey Web
After=network.target

[Service]
Type=simple
User=www-data
Group=www-data
WorkingDirectory=/var/www/journey
Environment=NODE_ENV=production
EnvironmentFile=/var/www/journey/.env
ExecStart=/usr/bin/node /var/www/journey/server/server.js
Restart=always
RestartSec=5

[Install]
WantedBy=multi-user.target
```

If `which node` prints something other than `/usr/bin/node`, use that path in `ExecStart` (it must be readable by `www-data`).

Set ownership and start:

```bash
sudo chown -R www-data:www-data /var/www/journey
sudo systemctl daemon-reload
sudo systemctl enable --now journey
sudo systemctl status journey
```

## 8. Configure Nginx Reverse Proxy

Create `/etc/nginx/sites-available/journey`:

```nginx
server {
    listen 80;
    server_name journey.example.com;

    # Videos of any size: no body limit, and stream uploads to Node instead of
    # storing each one on this machine's disk first.
    client_max_body_size 0;

    location / {
        proxy_pass http://127.0.0.1:3003;
        proxy_request_buffering off;
        proxy_http_version 1.1;
        proxy_set_header Host $host;
        proxy_set_header X-Real-IP $remote_addr;
        proxy_set_header X-Forwarded-For $proxy_add_x_forwarded_for;
        proxy_set_header X-Forwarded-Proto $scheme;
    }
}
```

Enable site:

```bash
sudo ln -s /etc/nginx/sites-available/journey /etc/nginx/sites-enabled/journey
sudo nginx -t
sudo systemctl reload nginx
```

## 9. Enable TLS (Let's Encrypt)

Install certbot and issue cert:

```bash
sudo apt install -y certbot python3-certbot-nginx
sudo certbot --nginx -d journey.example.com
```

After TLS is enabled, confirm:

- `PUBLIC_URL` in `.env` matches `https://journey.example.com`
- `sudo systemctl restart journey`

## 10. Add the First User

Open your domain in a browser and register the first account.

That first account is the server **admin**: it manages server-wide settings (weather, flight import, Journey AI, attachment storage) and accounts.

Accounts are invite-only after that. To add someone, open Settings → Users & invites, create an invite link (it works once and expires after 1–30 days) and send it to them. The link is shown only once.

Password requirement:

- minimum 8 characters

This service will store your location data, so please use a strong password.

## 11. Verification Checklist

- `https://journey.example.com/ping` returns `pong`, and `/health` returns `{"status":"ok","database":"ok"}`
- You can register and log in, and, when signed out, `/register` without an invite link says accounts are invite-only
- `/api-docs` page loads
- Pairing page `/pair` loads and displays a QR code
- Uploads and journeys persist after service restart

## Backups

Back up the database (`pg_dump`) together with the `photos/`, `avatars/` and `uploads/archive/` folders and the root `.env`. If you moved attachments to an external drive (Settings → Data & storage → Attachment storage), back up the `journey` folder on that drive too. The exact commands and the restore procedure are in [Backend Documentation → Backup and restore](./BACKEND.md#backup-and-restore). Settings → Data & storage → Export downloads one account's journeys as a portable file.

## Troubleshooting

While not too complex, things can go wrong occasionally. The first step is to check all relevant logs:

- Service logs:

```bash
sudo journalctl -u journey -f
```

- Nginx logs:

```bash
sudo tail -f /var/log/nginx/error.log
```

- Or if using PM2:
```
pm2 logs
```

- In regards to the database:
  - Make sure your `DATABASE_URL` is correct.
  - Ensure PostgreSQL is running: `sudo systemctl status postgresql`
  - Confirm user/db permissions in `psql` (biggest factor usually)
