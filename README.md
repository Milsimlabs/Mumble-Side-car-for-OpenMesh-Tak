Very much a WIP

> **Note:** Very much a WIP

# OpenMeshTak + Mumble Zero-Typing Voice Comms

Lightweight native Mumble (`murmurd`) + Python ZeroC Ice sidecar for **OpenMeshTak** (tested on 1 GB ARM64 SBCs such as Orange Pi Zero 3 and GCP `e2-micro` Free Tier VMs).

## Features
- **Automatic Channel Mirroring:** Polls active OpenMeshTak events every 5 seconds and creates matching Mumble channels (`Blue force`, `Red force`, etc.).
- **Strict Per-Team Isolation:** Enforces Mumble ACLs (`Enter`, `Speak`, `Whisper`) and authenticates each participant via ZeroC Ice `ServerAuthenticator` so users can only hear and speak in their assigned event group.
- **Zero-Typing Mobile & Desktop UI:** Injects a bottom safe-area **Join Voice** bar (with an `X` minimize / `Voice` restore pill) directly into OpenMeshTak's web portal via Caddy—pre-filling the participant's callsign, personal PIN, server host, and assigned channel into a one-click `mumble://` link.
- **Zero-SSH Web-UI Management:** Automatically updates the Mumble server address whenever you save your TAK Server public hostname in **Settings → TAK Server**, and automatically captures new Admin API keys created in the web UI.

---

## Option 1: Install on an Existing OpenMeshTak Host
1. Generate an **Admin API Key** (`omtk_ak_...`) in your OpenMeshTak web portal.
2. Run this single command on your OpenMeshTak host (no GitHub account required):
   ```bash
   bash <(curl -fsSL https://raw.githubusercontent.com/Milsimlabs/Mumble-Side-car-for-OpenMesh-Tak/refs/heads/main/install.sh)
   ```
3. Enter your initial public IP/domain and Admin API Key when prompted.
4. Forward **TCP `64738`** and **UDP `64738`** on your router/firewall to your OpenMeshTak host IP so remote Mumble clients can connect.

---

## Option 2: All-in-One Zero-Prompt Install on a goggle free tier VPS  (GCP `e2-micro` Free Tier / Fresh 1 GB VM)
Sets up a **2 GB swapfile**, **Docker log rotation**, **OpenMeshTak**, **Mumble**, **automatic container IP recovery on reboot**, and attempts **automatic GCP VPC firewall & static IP configuration** in one unattended command:

1. Run this single command on a fresh Ubuntu/Debian VM:
   ```bash
   bash <(curl -fsSL https://raw.githubusercontent.com/Milsimlabs/Mumble-Side-car-for-OpenMesh-Tak/refs/heads/main/install-gcp-e2micro.sh)
   ```
2. Open `https://<YOUR-VM-IP>:8443` in your browser and complete OpenMeshTak's first-time admin setup. *(If your VM's IAM permissions did not auto-open the VPC firewall, allow **TCP `8443`** and **TCP/UDP `64738`** in **GCP VPC Network → Firewall**.)*
3. *(Optional)* Save your custom domain in **Settings → TAK Server**—your Mumble server address updates automatically.
4. Generate an **Admin API Key** (`omtk_ak_...`) in OpenMeshTak's web UI—voice channel sync activates automatically within 5 seconds with zero SSH required.

---

## Management Commands
- **View live sync logs:** `sudo journalctl -u omt-mumble-sync -f`
- **Edit config (API token / host / port):** `sudo nano /opt/omt-mumble-sync/config.json`
- **Restart sync service:** `sudo systemctl restart omt-mumble-sync`


