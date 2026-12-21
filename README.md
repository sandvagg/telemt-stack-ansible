# Telemt Stack Ansible

[![License: MIT](https://img.shields.io/badge/License-MIT-blue.svg)](LICENSE)

Automated deployment of **Telemt (MTProto proxy) + Panel + Bot** via Ansible and Docker Compose. Idempotent, secure, and production-ready.

## Contents
- [Features](#features)
- [Requirements](#requirements)
- [Installation](#installation)
- [Configuration](#configuration)
- [WEB Mode](#web-mode)
- [Usage](#usage)
- [What's Created on Server](#whats-created-on-server)
- [Components](#components)
- [Upstream](#upstream)
- [Project Structure](#project-structure)
- [Security Notes](#security-notes)
- [Cleanup](#cleanup)
- [License](#license)

## Features
- **Modular deployment**: deploy only the core, or add the panel and/or Telegram bot
- **Flexible panel authentication**: plain-text password (hashed automatically) or a pre-built bcrypt hash
- **Auto-generated secrets**: JWT, panel password hash, telemt API token, and user secrets are created on first run
- **WEB mode**: telemt HTTP transport behind a reverse proxy with website masking (TLS terminates on the proxy)
- **Automatic Docker install**: Ansible installs Docker on clean Debian/Ubuntu hosts

## Requirements

**Control node** (where Ansible runs):
- Linux/macOS with Python 3.9+
- `git`, `make`, `python3-venv`
- SSH key for server access

**Target server**:
- Debian 11/12/13 or Ubuntu 20.04+
- SSH key-based access
- `sudo` privileges for the user

## Installation

1. Clone and enter the directory:
```bash
git clone https://github.com/sandvagg/telemt-stack-ansible.git
cd telemt-stack-ansible
```

2. Set up the environment and dependencies:
```bash
python3 -m venv .venv
source .venv/bin/activate
pip install -r ansible-requirements.txt
ansible-galaxy collection install -r ansible-collections-requirements.yml
```

3. Initialize local configuration files:
```bash
make init
```

## Configuration

Edit three files to match your infrastructure.

### `inventory/hosts.ini`
```ini
[telemt_servers]
my-vps ansible_host=123.123.123.123 ansible_user=vps_user ansible_ssh_private_key_file=~/.ssh/id_ed25519
# or with a sudo password
# my-vps ansible_host=123.123.123.123 ansible_user=vps_user ansible_become_password=your_sudo_password

[telemt_servers:vars]
ansible_become=yes
ansible_python_interpreter=auto_silent
```

### `group_vars/all.yml`
```yaml
deploy_panel: true
deploy_bot: false

telemt_public_host: "your.server.ip"
telemt_public_port: 443
telemt_inner_port: 443
telemt_tls_domain: "fake.domain.com"
telemt_announce_ip: "your.server.ip"

# API is reachable from Docker networks; 127.0.0.1/32 is required for healthcheck
telemt_api_whitelist:
  - "172.16.0.0/12"
  - "127.0.0.1/32"

telemt_base_dir: "/opt/telemt-stack"
telemt_config_dir: "{{ telemt_base_dir }}/telemt_config"
telemt_public_dir: "{{ telemt_base_dir }}/telemt_public"
```

See `group_vars/all.yml.example` for the full list of variables with comments.

### `secrets/secrets.yml`
```yaml
# === Panel Authentication (choose one method) ===

# Method A: plain password (recommended)
panel_password: "MySecurePass123"
panel_password_hash: ""  # Leave empty to auto-generate the hash

# Method B: pre-built bcrypt hash
# panel_password: ""
# panel_password_hash: "$2b$10$..."  # bcrypt, rounds=10

# === Other Secrets ===
bot_token: "123456789:AAH..."
bot_admin_ids:
  - 123456789

# Leave empty to auto-generate on first deploy
telemt_api_auth_header: ""

# Leave empty to auto-generate user secrets
telemt_users:
  user1: ""
```

## WEB Mode

WEB mode enables telemt HTTP transport on an internal port (`telemt_web_listener_port`, default `18080`) and masks traffic as a regular HTTPS website. TLS terminates on a reverse proxy (HAProxy/nginx); traffic to telemt is plain HTTP on `127.0.0.1:18080`.

```yaml
deploy_web_proxy: true
telemt_web_host: "your.domain"
telemt_web_public_addr: "your.server.ip:443"
telemt_web_listener_port: 18080
telemt_web_carrier: "https"            # https | https-lanes | websocket | websocket-lanes
telemt_web_trusted_proxy_cidrs:        # reverse proxy addresses as seen inside the container
  - "127.0.0.1/32"
  - "172.16.0.0/12"
telemt_web_decoy_mode: "static_directory"
telemt_web_decoy_directory: "/etc/telemt/telemt_public"
telemt_web_secret_mode: "dd"
telemt_web_max_sessions: 8
telemt_web_max_streams: 512
telemt_web_max_streams_per_session: 64
```

Important notes:
- **FakeTLS secrets (`ee`) are not supported in WEB mode** — use `dd` or `plain`.
- WEB profiles are generated automatically for every user from `secrets.yml` -> `telemt_users`.
- With `telemt_web_decoy_mode: "static_directory"`, the playbook creates `telemt_public/index.html` and mounts the directory at `/etc/telemt/telemt_public`. The alternative is `http_upstream` with `telemt_web_decoy_upstream`.
- `telemt_web_trusted_proxy_cidrs` must contain the addresses the reverse proxy connects from (usually the Docker gateway or proxy network). Do not use `0.0.0.0/0`.
- `telemt_public_port` is still published by Docker; if clients use only the reverse proxy, close the direct port with a firewall (UFW does not filter Docker-published ports — use the `DOCKER-USER` chain).

Minimal HAProxy example (TLS on 443, backend is the telemt WEB port):
```haproxy
frontend telemt_https
    bind :443 ssl crt /etc/haproxy/certs/your.domain.pem alpn h2,http/1.1
    mode http
    http-request del-header X-Forwarded-For
    http-request set-header X-Forwarded-For %[src]
    default_backend telemt_web

backend telemt_web
    mode http
    server telemt_local 127.0.0.1:18080 proto h1
```

## Usage

### Check & Deploy
```bash
make check    # Ansible syntax check only (no changes)
make diff     # Show config diffs (read-only)
make deploy   # Full deployment based on all.yml settings
```

### Quick Combinations (temporary overrides for `all.yml`)
```bash
make deploy-minimal     # Telemt only (proxy core)
make deploy-with-panel  # Telemt + Panel
make deploy-with-bot    # Telemt + Bot
```

### Logs
```bash
make logs     # Follow container logs over SSH
```

## What's Created on Server

### Directory Structure
```bash
/opt/telemt-stack/                 # telemt_base_dir
├── docker-compose.yml             # Generated Compose file
├── telemt_config/
│   └── telemt.toml                # Proxy core configuration
├── telemt_public/
│   └── index.html                 # Decoy page for WEB mode (static_directory)
├── panel-config/
│   └── config.toml                # Panel configuration (if deploy_panel)
└── bot/
    └── logs/                      # Bot logs (if deploy_bot)
```

### Docker Resources
| Resource | Name | Description |
|---|---|---|
| **Network** | `telemt-net` | Dedicated `bridge` network for stack containers |
| **Container** | `telemt` | MTProto proxy core (always deployed) |
| **Container** | `telemt-panel` | Web management panel (if `deploy_panel: true`) |
| **Container** | `telemt-bot` | Telegram bot (if `deploy_bot: true`) |

### System Changes
- **Docker Engine & Compose Plugin**: installed automatically (Debian/Ubuntu)
- **UFW**: opens `telemt_public_port/tcp` when UFW is active and `telemt_ufw_allow_public_port: true`
- **Containers**: `cap_drop: ALL`, `read_only`, `no-new-privileges`, `tmpfs` for `/tmp`

> All operations are idempotent. Re-running `make deploy` updates only changed files and restarts affected services.

## Components

| Flag | Component | Description |
|---|---|---|
| `deploy_panel` | Web Panel | Installs `telemt-panel` (default: `true`) |
| `deploy_bot` | Telegram Bot | Installs `telemt-bot` (default: `false`) |

> **The `telemt` core is always installed.**

## Upstream

| Component | Repository | Docker Image |
|---|---|---|
| **Telemt** (core) | [telemt/telemt](https://github.com/telemt/telemt) | `ghcr.io/telemt/telemt:3.5.7` |
| **Panel** (web UI) | [amirotin/telemt_panel](https://github.com/amirotin/telemt_panel) | `ghcr.io/amirotin/telemt_panel:0.5.2` |
| **Bot** (Telegram) | [sandvagg/telemt-bot](https://github.com/sandvagg/telemt-bot) | `ghcr.io/sandvagg/telemt-bot:1.0.3` |

## Project Structure

```
telemt-stack-ansible/
├── playbooks/deploy.yml              # Main playbook (2 plays: secrets -> deploy)
├── templates/
│   ├── docker-compose.yml.j2
│   ├── telemt.toml.j2
│   └── panel-config.toml.j2
├── group_vars/
│   └── all.yml.example               # Public variables (IPs, ports, flags)
├── secrets/
│   ├── secrets.yml.example           # Secrets template
│   └── secrets.yml                   # Created/filled locally (gitignored)
├── inventory/
│   ├── hosts.ini.example             # Inventory template
│   └── vagrant.ini                   # Local test environment
├── ansible-collections-requirements.yml
├── ansible-requirements.txt
├── Makefile
├── ansible.cfg
└── README.md
```

## Security Notes

### API Access Control
The Telemt API is protected by two layers:
1. **Network isolation**: the API port is published only on host `127.0.0.1`; containers reach it over the Docker network.
2. **Whitelist and token**: `telemt_api_whitelist` limits source CIDRs, and `telemt_api_auth_header` (generated in `secrets.yml`) sets the expected `Authorization` header value. An empty token disables header checks.

`127.0.0.1/32` in the whitelist is required for the `telemt` container healthcheck (it probes the API from inside). Without it, healthcheck fails with `invalid HTTP response headers`.

> For host-side debugging, add `"127.0.0.1/32"` to the whitelist and send the `Authorization` header with `curl`.

### Access to Service Files
By default, only the `telemt` user can read service directories. To read logs/configs without `sudo`:
```bash
sudo usermod -aG telemt $USER  # re-login afterwards
```

### Panel and Docker
The panel mounts `/var/run/docker.sock:ro` to read container logs and mounts the clean `telemt` config read-write. This is convenient but grants broad Docker API access; bind the panel to `127.0.0.1` only and do not expose it publicly.

### Password Management
- If `panel_password` is set (plain text), the hash is auto-generated and stored in `panel_password_hash`.
- Changing `panel_password` regenerates the hash on the next deploy.
- If only `panel_password_hash` is set (no plain password), hash-only mode is used.

## Cleanup

To completely remove the stack from the target server:

```bash
# 1. Stop and remove containers and networks
ssh user@host 'docker compose -f /opt/telemt-stack/docker-compose.yml down'

# 2. Remove unused images, containers, and volumes (optional)
ssh user@host 'docker system prune -af --volumes'

# 3. Remove the project directory
ssh user@host 'sudo rm -rf /opt/telemt-stack'

# 4. Remove Docker if it is no longer needed (optional)
ssh user@host 'sudo apt purge -y docker-ce docker-ce-cli containerd.io docker-buildx-plugin docker-compose-plugin && sudo apt autoremove -y'
```

> **Warning:** this operation is irreversible. All proxy users, logs, and configurations will be permanently deleted. Make backups beforehand.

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
