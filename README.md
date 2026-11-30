> **Note:** Very much a WIP currently tested on Ubuntu 22.04, orange pi zero 3

# OpenMeshTak + Mumble Zero-Typing Voice Comms

Lightweight native Mumble (`murmurd`) + Python ZeroC Ice sidecar for **OpenMeshTak** (tested on 1 GB ARM64 SBCs such as Orange Pi Zero 3 and GCP `e2-micro` Free Tier VMs).

## Features
- **Automatic Channel Mirroring:** Polls active OpenMeshTak events every 5 seconds and creates matching Mumble channels (`Blue force`, `Red force`, etc.).
- **Strict Per-Team Isolation:** Enforces Mumble ACLs (`Enter`, `Speak`, `Whisper`) and authenticates each participant via ZeroC Ice `ServerAuthenticator` so users can only hear and speak in their assigned event group.
- **Zero-Typing Mobile & Desktop UI:** Injects a bottom safe-area **Join Voice** bar (with an `X` minimize / `Voice` restore pill) directly into OpenMeshTak's web portal via Caddy—pre-filling the participant's callsign, personal PIN, server host, and assigned channel into a one-click `mumble://` link.
- **Zero-SSH Web-UI Management:** Automatically provisions its own `"Mumble Auto-Sync"` API client & key on your first Web UI admin login, captures rotated API keys automatically, and syncs the Mumble server address whenever you save your hostname in **Settings → TAK Server**.
- **Aligned TLS & Non-Destructive Proxy:** Aligns Mumble's TLS certificate with OpenMeshTak's server certificate and updates only Caddy's `reverse_proxy` target without overwriting custom TLS/domain rules.

---

## Option 1: Install on an Existing OpenMeshTak Host
1. Run this single command on your OpenMeshTak host (no GitHub account required):
   ```bash
   bash <(curl -fsSL https://raw.githubusercontent.com/Milsimlabs/Mumble-Side-car-for-OpenMesh-Tak/refs/heads/main/install.sh)
   ```
2. Enter your initial public IP/domain (and optional Admin API Key—or leave blank to auto-create on your next Web UI login).
3. Forward **TCP `64738`** and **UDP `64738`** on your router/firewall to your OpenMeshTak host IP so remote Mumble clients can connect.

---

## Option 2: All-in-One Zero-Prompt Install (GCP `e2-micro` Free Tier / Fresh 1 GB VM)
Sets up a **2 GB swapfile**, **Docker log rotation**, **OpenMeshTak**, **Mumble**, **Caddy HTTPS (`:443`)**, and attempts **automatic GCP VPC firewall & static IP configuration** in one unattended command:

1. Run this single command on a fresh Ubuntu/Debian VM:
   ```bash
   bash <(curl -fsSL https://raw.githubusercontent.com/Milsimlabs/Mumble-Side-car-for-OpenMesh-Tak/refs/heads/main/install-gcp-e2micro.sh)
   ```
2. Open `https://<YOUR-VM-IP>` in your browser, accept the self-signed certificate warning, and complete OpenMeshTak's first-time admin setup using the **OMT Setup Bootstrap Token** printed at the end of the installer *(use a standard email format such as `admin@example.org`)*.
   - *(If your VM's IAM permissions did not auto-open the VPC firewall, allow **TCP `80`, `443`, `8443`, `8446`, `8089`** and **TCP/UDP `64738`** in **GCP VPC Network → Firewall**.)*
3. Log into the OpenMeshTak Web UI—voice channel sync provisions its own API key and activates automatically within 5 seconds with zero SSH required.

---

## Management Commands
- **View live sync logs:** `sudo journalctl -u omt-mumble-sync -f`
- **Edit config (API token / host / port):** `sudo nano /opt/omt-mumble-sync/config.json`
- **Restart sync service:** `sudo systemctl restart omt-mumble-sync`
