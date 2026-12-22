# Telemt Stack Ansible

[![License: MIT](https://img.shields.io/badge/License-MIT-blue.svg)](LICENSE)

Automated deployment of **Telemt (MTProto proxy) + Panel + Bot** via Ansible & Docker Compose. Idempotent, secure, and production-ready.

## Content
- [Features](#features)
- [Requirements](#requirements)
- [Installation](#installation)
- [Configuration](#configuration)
- [WEB Mode](#web-mode)
- [Usage](#usage)
- [Backups](#backups)
- [What's Created on Server](#whats-created-on-server)
- [Components](#components)
- [Upstream](#upstream)
- [Project Structure](#project-structure)
- [Security Notes](#security-notes)
- [Cleanup](#cleanup)
- [License](#license)

## Features
- **Modular deployment**: Deploy only the components you need (core + optional panel/bot)
- **Flexible authentication**: Set panel password as plain text (auto-hashed) or provide pre-hashed bcrypt
- **Auto-generated secrets**: JWT, API token, password hashes, and user secrets created on first run if not filled manually
- **WEB mode**: Telemt HTTP transport behind a TLS reverse proxy
- **Docker auto-install**: Ansible automatically installs Docker on bare Debian/Ubuntu servers

## Requirements

**Control Node** (where you run Ansible):
- Linux/macOS with Python 3.9+
- `git`, `make`, `python3-venv`
- SSH key for server access

**Target Server**:
- Debian 11/12/13 or Ubuntu 20.04+
- SSH key-based access
- `sudo` privileges for the user

## Installation

1. Clone & enter directory:
```bash
git clone https://github.com/sandvagg/telemt-stack-ansible.git
cd telemt-stack-ansible
```

2. Setup environment & install dependencies:
```bash
python3 -m venv .venv
source .venv/bin/activate
pip install -r ansible-requirements.txt
ansible-galaxy collection install -r ansible-collections-requirements.yml
```

3. Initialize configuration files:
```bash
make init
```

## Configuration

Edit three files to match your infrastructure:

### `inventory/hosts.ini`
```ini
[telemt_servers]
my-vps ansible_host=123.123.123.123 ansible_user=vps_user ansible_ssh_private_key_file=~/.ssh/id_ed25519
# or with sudo password
my-vps ansible_host=123.123.123.123 ansible_user=vps_user ansible_become_password=your_sudo_password

[telemt_servers:vars]
ansible_become=yes
ansible_python_interpreter=auto_silent
```

### `group_vars/all.yml`
```yaml
telemt_public_host: "your.server.ip"    # ← IP or domain for tg:// links
telemt_tls_domain: "fake.domain.com"    # ← domain for TLS masking (not a real domain!)
deploy_panel: true                      # ← set to false if you don't need the web panel
deploy_bot: false                       # ← set to true if you need the Telegram bot

# API Security: Docker network + loopback for the container healthcheck
telemt_api_whitelist:
  - "172.16.0.0/12"   # Docker default pool (containers can access API)
  - "127.0.0.1/32"    # Required for the container healthcheck
```

### `secrets/secrets.yml`
```yaml
# === Panel Authentication (Choose ONE method) ===
panel_admin_username: "panel_admin"      # must not be "admin"

# Method A: Plain password (recommended)
# The hash will be auto-generated on first deploy
panel_password: "MySecurePass123"
panel_password_hash: ""  # Leave empty for auto-generation

# Method B: Pre-hashed password (advanced)
# panel_password: ""
# panel_password_hash: "$2b$10$..."  # bcrypt, rounds=10

# === Other Secrets ===
bot_token: "123456789:AAH..."           # from @BotFather
bot_admin_ids:                          # your Telegram UID (as integers)
  - 123456789

# Auto-generated fields (filled on first run if empty):
panel_jwt_secret: ""
telemt_api_auth_header: ""
telemt_users:
  user1: ""
```

## WEB Mode

WEB mode enables the Telemt HTTP transport on `telemt_web_listener_port` (default `18080`) and disguises it as a normal HTTPS site. TLS terminates on a reverse proxy; telemt receives plain HTTP on `127.0.0.1:18080`.

```yaml
deploy_web_proxy: true
telemt_web_host: "your.domain"
telemt_web_public_addr: "your.server.ip:443"
telemt_web_trusted_proxy_cidrs:
  - "127.0.0.1/32"
  - "172.16.0.0/12"
telemt_web_decoy_mode: "static_directory"
telemt_web_decoy_directory: "/etc/telemt/telemt_public"
telemt_web_secret_mode: "dd"
```

- FakeTLS secrets (`ee`) are not supported in WEB mode; use `dd` or `plain`.
- `telemt_web_trusted_proxy_cidrs` must be non-empty and contain the reverse proxy addresses as seen inside the container; do not use `0.0.0.0/0`.
- When clients use only the reverse proxy, set `telemt_ufw_allow_public_port: false` and keep the direct port closed.
- See `group_vars/all.yml.example` for all WEB variables.

Minimal HAProxy backend:
```haproxy
defaults
    mode http
    timeout client 65s
    timeout server 65s

frontend telemt_https
    bind :443 ssl crt /etc/haproxy/certs/your.domain.pem alpn h2,http/1.1
    http-request del-header X-Forwarded-For
    http-request set-header X-Forwarded-For %[src]
    default_backend telemt_web

backend telemt_web
    mode http
    retries 0
    server telemt_local 127.0.0.1:18080 proto h1
```

## Usage

### Check & Deploy
```bash
make check    # Ansible syntax check only (safe, no remote changes)
make plan     # Preview changes with --check --diff (read-only, no remote or secret changes)
make deploy   # Full deployment based on all.yml settings
make backup   # Create a timestamped stack configuration backup on target hosts
```

### Quick Combinations (temporarily override `all.yml`)
```bash
make deploy-minimal     # Only Telemt (proxy core)
make deploy-with-panel  # Telemt + Panel
make deploy-with-bot    # Telemt + Bot
```

## Backups

`make backup` creates a timestamped archive of the stack configuration on each target host.

- Archive: `/var/backups/telemt-stack/telemt-stack-<UTC timestamp>.tar.gz`, owner `root:root`, mode `0600`.
- Directory: `/var/backups/telemt-stack/`, owner `root:root`, mode `0700`.
- Contents under `/opt/telemt-stack`: `docker-compose.yml`, `telemt_config/`, `telemt_public/`, `panel-config/`, and `bot/bot.env` when present.
- Retention: archives matching `telemt-stack-*.tar.gz` older than `telemt_backup_retention_days` (default `7`) are removed.
- Set `telemt_backup_dir` to change the backup directory.

Archives contain stack secrets, including `bot/bot.env` and API or panel credentials when those files exist.

## What's Created on Server

Running `make deploy` provisions the following on the target host:

### Directory Structure
```bash
/opt/telemt-stack/                 # telemt_base_dir
├── docker-compose.yml             # Generated Compose file
├── telemt_config/
│   └── telemt.toml                # Proxy core configuration
├── telemt_public/
│   └── index.html                 # Decoy page for WEB mode
├── panel-config/
│   └── config.toml                # Panel configuration (if deployed)
└── bot/
    ├── bot.env                    # Bot environment variables (mode 0640)
    └── logs/                      # Bot logs directory
```

### 🐳 Docker Resources
| Resource | Name | Description |
|----------|------|-------------|
| **Network** | `telemt-net` | Isolated `bridge` network for container communication |
| **Container** | `telemt` | MTProto proxy core (always deployed) |
| **Container** | `telemt-panel` | Web management interface (if `deploy_panel: true`) |
| **Container** | `telemt-bot` | Telegram management bot (if `deploy_bot: true`) |

### ⚙️ System Changes
- **Docker Engine & Compose Plugin**: Installed automatically (Debian/Ubuntu only)
- **UFW Firewall**: Port `telemt_public_port/tcp` opened if UFW is active and `telemt_ufw_allow_public_port: true`
- **File Permissions**: Directories `0750`, configs `0640`, `bot.env` `0640`, local secrets `0600`
- **Container Hardening**: `cap_drop: ALL`, `read_only: true`, `no-new-privileges: true`, `tmpfs` for `/tmp`

> All operations are idempotent. Re-running `make deploy` updates only changed files and restarts affected services.

## Components

| Flag | Component | Description |
|------|-----------|-------------|
| `deploy_panel` | Web Panel | Installs `telemt-panel` (default: `true`) |
| `deploy_bot`   | Telegram Bot | Installs `telemt-bot` (default: `false`) |

> **The `telemt` core is always installed.**

## Upstream

This project orchestrates the following components:

| Component | Repository | Docker Image |
|-----------|------------|--------------|
| **Telemt** (Proxy Core) | [telemt/telemt](https://github.com/telemt/telemt) | `ghcr.io/telemt/telemt:3.5.17` |
| **Panel** (Web UI) | [amirotin/telemt_panel](https://github.com/amirotin/telemt_panel) | `ghcr.io/amirotin/telemt_panel:0.6.2` |
| **Bot** (Telegram) | [sandvagg/telemt-bot](https://github.com/sandvagg/telemt-bot) | `ghcr.io/sandvagg/telemt-bot:1.0.4` |

## Project Structure

```
telemt-stack-ansible/
├── playbooks/
│   ├── deploy.yml                # Main playbook (2 plays: secrets → deploy)
│   └── backup.yml                # Timestamped configuration backups
├── templates/                    # Jinja2 configuration templates
│   ├── docker-compose.yml.j2
│   ├── telemt.toml.j2
│   ├── panel-config.toml.j2
│   └── bot.env.j2
├── group_vars/
│   └── all.yml.example           # Public variables (IPs, ports, flags)
├── secrets/
│   ├── secrets.yml.example       # Secrets template
│   └── secrets.yml               # Local secrets (gitignored)
├── .github/workflows/ci.yml      # CI lint, syntax, and template checks
├── .ansible-lint                 # ansible-lint configuration
├── .yamllint.yml                 # yamllint configuration
├── inventory/
│   └── hosts.ini.example         # Inventory template
├── ansible-collections-requirements.yml
├── ansible-requirements.txt
├── requirements-lint.txt
├── Makefile                      # Convenient commands
├── ansible.cfg                   # Ansible settings
└── README.md
```

## Security Notes

### API Access Control
The Telemt API is protected by two layers:
1. **Network isolation**: API port published only on host `127.0.0.1`; containers communicate via Docker network.
2. **Whitelist and token**: `telemt_api_whitelist` limits source CIDRs, and `telemt_api_auth_header` sets the expected `Authorization` value. `127.0.0.1/32` is required for the container healthcheck.

> To access the API from the host, use `curl` with the configured `Authorization` header.

### Access to Service Files
Directories are `0750` and service configs are `0640` with the `telemt` group, so the deploy user can read configs and logs without `sudo` after re-login. The playbook adds the SSH deploy user to the `telemt` group by default (`telemt_add_deploy_user_to_group: true`). Edit configs in `group_vars/all.yml` and deploy with Ansible rather than editing generated files on the server.

### Dry Run and Privileges
- `make check` checks playbook syntax locally.
- `make plan` runs `--check --diff` and changes nothing locally or remotely. The local secrets play does not write `secrets/secrets.yml` in check mode.
- `make deploy` applies changes. Only tasks that require root use `become`: Docker apt setup, Docker GPG key, repository, package cache, package install, Docker service, system user and group creation, adding the deploy user to the `telemt` group, directory creation, config templates, UFW, starting the stack, and the restart handler. Validation, fact gathering, and read-only checks run as the SSH user.
- `make backup` uses `become` on target hosts to create `/var/backups/telemt-stack/`, write the root-only archive, and remove expired archives. The archive contains stack secrets.
- Access to the Docker socket is equivalent to root, regardless of file permissions.

### Password Management
- If you set `panel_password` (plain), the hash is auto-generated and stored in `panel_password_hash`.
- Changing `panel_password` triggers hash regeneration on next deploy.
- If only `panel_password_hash` is set (no plain), the system operates in "hash-only" mode
- `panel_admin_username` must not be `admin` or empty.

## Cleanup

To completely remove the stack from the target server, run the following commands (or execute via SSH):

```bash
# 1. Stop & remove containers and networks
ssh user@host 'docker compose -f /opt/telemt-stack/docker-compose.yml down'

# 2. Clean up unused images, containers, and volumes (optional)
ssh user@host 'docker system prune -af --volumes'

# 3. Remove the project directory
ssh user@host 'sudo rm -rf /opt/telemt-stack'

# 4. (Optional) Remove Docker if it's no longer needed
ssh user@host 'sudo apt purge -y docker-ce docker-ce-cli containerd.io docker-buildx-plugin docker-compose-plugin && sudo apt autoremove -y'
```

> **Warning:** This operation is irreversible. All proxy users, logs, and configurations will be permanently deleted. Ensure you have backups if needed.

## License

The project is distributed under the **MIT** license:

```text

Copyright (c) 2026 sandvagg

Permission is hereby granted, free of charge, to any person obtaining a copy
of this software and associated documentation files (the "Software"), to deal
in the Software without restriction, including without limitation the rights
to use, copy, modify, merge, publish, distribute, sublicense, and/or sell
copies of the Software, and to permit persons to whom the Software is
furnished to do so, subject to the following conditions:

The above copyright notice and this permission notice shall be included in all
copies or substantial portions of the Software.

THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE
SOFTWARE.
```
