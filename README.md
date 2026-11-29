Very much a WIP

cat << 'EOF' > ~/openmeshtak-mumble-comms/README.md
# OpenMeshTak + Mumble Zero-Typing Voice Comms

Lightweight native Mumble (`murmurd`) + Python ZeroC Ice sidecar for **OpenMeshTak** (tested on 1 GB ARM64 SBCs such as Orange Pi Zero 3).

## Features
- **Automatic Channel Mirroring:** Polls active OpenMeshTak events every 5 seconds and creates matching Mumble channels (`Blue force`, `Red force`, etc.).
- **Strict Per-Team Isolation:** Enforces Mumble ACLs (`Enter`, `Speak`, `Whisper`) and authenticates each participant via ZeroC Ice `ServerAuthenticator` so users can only hear and speak in their assigned event group.
- **Zero-Typing Mobile & Desktop UI:** Injects a bottom safe-area **Join Voice** bar (with an `X` minimize / `Voice` restore pill) directly into OpenMeshTak's web portal via Caddy—pre-filling the participant's callsign, personal PIN, server host, and assigned channel into a one-click `mumble://` link.
- **Auto-Synced Public Hostname:** Automatically updates the Mumble server address whenever you save your TAK Server public hostname in **Settings → TAK Server**.

## Quick Install (One-Line Command)
1. Generate an **Admin API Key** (`omtk_ak_...`) in your OpenMeshTak web portal.
2. Run this single command on your OpenMeshTak host (no GitHub account required):
   ```bash
   bash <(curl -fsSL https://raw.githubusercontent.com/Milsimlabs/Mumble-Side-car-for-OpenMesh-Tak/refs/heads/main/install.sh)
   ```
3. Enter your initial public IP/domain and Admin API Key when prompted.
4. Forward **TCP `64738`** and **UDP `64738`** on your router/firewall to your OpenMeshTak host IP so remote Mumble clients can connect.

## Management Commands
- **View live sync logs:** `sudo journalctl -u omt-mumble-sync -f`
- **Edit config (API token / host / port):** `sudo nano /opt/omt-mumble-sync/config.json`
- **Restart sync service:** `sudo systemctl restart omt-mumble-sync`
EOF


