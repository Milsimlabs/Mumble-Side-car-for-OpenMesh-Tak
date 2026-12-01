> **Note:** Very much a WIP 
currently being tested on Ubuntu 22.04 (orange pi zero 3) and Goggle Cloud "e2-micro" (Free Teir) VM


# Mumble Side-Car for OpenMeshTak

Automated Mumble voice server & zero-typing portal integration for **OpenMeshTak**.

* **Automatic Team Channels & ACLs:** Mirrors active OpenMeshTak events and team groups into isolated Mumble voice channels every 5 seconds.
* **Zero-Typing Mobile Join:** Injects a floating **Join Voice** button onto the OpenMeshTak home screen (`/`) that logs players straight into their assigned Mumble channel with one tap.
* **Works Everywhere:** Runs on a **Google Cloud Always-Free `e2-micro` (1 GB RAM)** VM, an **existing OpenMeshTak installation**, or **Raspberry Pi / Orange Pi SBCs on Ubuntu 22.04+**.

---

## Option A: Fresh and full  Install on Google Cloud Always-Free `e2-micro`

### Step 1: Create Your Free Google Cloud `e2-micro` VM
1. Open the [Google Cloud Console](https://google.com) and go to **Compute Engine → VM instances → Create instance**.
2. Configure the instance to stay within Google Cloud's **Always Free** tier:
   * **Region:** `us-west1` (Oregon), `us-central1` (Iowa), or `us-east1` (South Carolina)
   * **Machine configuration:** Series **E2** → Machine type **`e2-micro`** (2 vCPU, 1 GB memory)
   * **Provisioning model:** **Standard** *(do not pick Spot)*
   * **Boot disk:** Default Debian or Ubuntu image, **Standard persistent disk** up to **30 GB**
   * **Firewall:** Check **Allow HTTP traffic** and **Allow HTTPS traffic**
3. Click **Create** and note your VM's **External IPv4 address** on the VM instances table (for example, `34.70.79.19`).
4. *(Recommended)* Go to **VPC network → IP addresses** and promote your VM's External IPv4 address from **Ephemeral** to **Static** (free while attached to a running `e2-micro` VM) so the IP never changes on reboot.

### Step 2: Open Firewall Ports *Before* Installing
> **Important:** Open the firewall **before** running the installer. OpenMeshTak's initial setup bootstrap token expires **15 minutes** after installation—opening the firewall first lets you log into the web portal immediately without needing to regenerate the token.

1. In the Google Cloud Console, go to **VPC network → Firewall → Create firewall rule**.
2. Enter the following settings:
   * **Name:** `allow-openmeshtak-mumble`
   * **Direction of traffic:** `Ingress`
   * **Action on match:** `Allow`
   * **Targets:** `All instances in the network`
   * **Source IPv4 ranges:** `0.0.0.0/0`
3. Under **Protocols and ports**, select **Specified protocols and ports**:
   * Check **TCP** and enter: `80, 443, 8443, 8446, 8089, 64738`
   * Check **UDP** and enter: `64738`
4. Click **Create**.

*(Alternatively, run this single command in **GCP Cloud Shell** (`>_` icon in the top-right bar of Google Cloud Console):)*
```bash
gcloud compute firewall-rules create allow-openmeshtak-mumble --allow=tcp:80,tcp:443,tcp:8443,tcp:8446,tcp:8089,tcp:64738,udp:64738 --direction=INGRESS --source-ranges=0.0.0.0/0
```

### Step 3: Run the One-Line Installer
1. In **Compute Engine → VM instances**, click **SSH** next to your `e2-micro` VM.
2. Paste and run:
   ```bash
   bash <(curl -fsSL https://raw.githubusercontent.com/Milsimlabs/Mumble-Side-car-for-OpenMesh-Tak/refs/heads/main/install-gcp-e2micro.sh)
   ```
3. Wait **4–6 minutes** for Docker images to pull and extract on the `e2-micro` CPU (do not press `Ctrl+C` while pulling).
4. When finished, note your **`Web Portal` URL** (`https://<YOUR-EXTERNAL-IPV4>`) and **`OMT Setup Bootstrap Token`** (`omtk_bootstrap_...`).

### Step 4: Complete First-Time Setup (Within 15 Minutes)
> **Email Address Required:** You **must enter a valid email address** (such as `admin@example.org`) to complete the initial administrator setup and log in. OpenMeshTak will reject the setup form if the email field is left blank, uses only a username, or uses a `.localhost` domain.

1. Open **`https://<YOUR-EXTERNAL-IPV4>`** in your browser and accept the self-signed certificate warning (**Advanced → Proceed**).
2. Paste your **`OMT Setup Bootstrap Token`** (`omtk_bootstrap_...`) with **no extra spaces**.
3. Enter a valid **Email Address** (e.g., `admin@example.org`), choose your admin username and password, and submit.
4. Once you log in, the Mumble side-car automatically creates and saves its OpenMeshTak API key (`/opt/omt-mumble-sync/config.json`) and begins syncing events and team voice channels immediately.

---

## Option B: Adding the Side-Car to an Already-Installed OpenMeshTak Server

The installer automatically detects an existing OpenMeshTak Docker deployment and attaches the Mumble side-car without wiping your database, events, or users:

1. **SSH into your existing OpenMeshTak host** and run the exact same one-liner:
   ```bash
   bash <(curl -fsSL https://raw.githubusercontent.com/Milsimlabs/Mumble-Side-car-for-OpenMesh-Tak/refs/heads/main/install.sh)
   ```
2. **How it attaches automatically:**
   * Detects your running OpenMeshTak Docker Compose directory and leaves your existing containers and SQLite/Postgres data untouched.
   * Installs `mumble-server`, compiles `Murmur.ice`, and starts `omt-mumble-sync.service` on port `6503`.
   * Routes your existing Caddy reverse proxy through `:6503` so the floating **Join Voice** button appears on `/`.
3. **Open Mumble ports on your firewall / router:**
   * Allow **TCP `64738`** and **UDP `64738`** in your host firewall (`ufw allow 64738/tcp && ufw allow 64738/udp`) and port-forward them on your router if hosting over the internet.
4. **Activate API Sync (1 Login):**
   * Log out and back into your OpenMeshTak Web UI once (or create a new API key in **Settings → API Clients**) so the proxy captures a valid `omtk_ak_...` token into `/opt/omt-mumble-sync/config.json`.

---

## Option C: Installing on a Raspberry Pi or Orange Pi (Ubuntu 22.04)

Both **64-bit (`arm64`) Raspberry Pi (Pi 3B+, Pi 4, Pi 5)** and **Orange Pi (Zero 3, 3B, 5)** running **Ubuntu 22.04 LTS** are supported out of the box:

1. **Flash Ubuntu Server 22.04 LTS (64-bit / `arm64`)** onto your microSD card using Raspberry Pi Imager or balenaEtcher, boot the board, and connect via SSH.
2. **Run the one-line installer:**
   ```bash
   bash <(curl -fsSL https://raw.githubusercontent.com/Milsimlabs/Mumble-Side-car-for-OpenMesh-Tak/refs/heads/main/install-gcp-e2micro.sh)
   ```
3. **Built-in Ubuntu 22.04 & Low-RAM Safeguards:**
   * **2 GB Swapfile:** Automatically creates `/swapfile` on 1 GB / 2 GB boards (such as Orange Pi Zero 3 or Raspberry Pi 3B+) so Docker never runs out of memory.
   * **Ubuntu 22.04 `python3-zeroc-ice` Fix:** Automatically patches the missing `Ice.Py3.IceFuture` import bug in Ubuntu 22.04's `python3-zeroc-ice` package so `sync.py` starts cleanly without manual Python fixes.
   * **Local LAN & Field Router Ready:** Uses your board's LAN IP (`192.168.x.x`) and a 10-year self-signed TLS certificate (`:443`) so players on a local Wi-Fi router can connect completely offline without internet access or DNS.
4. **Complete Setup:**
   * Open `https://<PI-LAN-IP>` on your phone or laptop, accept the certificate warning, enter your printed `omtk_bootstrap_...` token with a valid email address (e.g., `admin@example.org`), and log in.

---

## Troubleshooting

### Bootstrap Token Expired (or Setup Form Rejected)
* **Invalid Email Format:** Make sure you entered a standard email address (like `admin@example.org`)—OpenMeshTak will not complete admin setup without a valid email address.
* **Expired Token (15-Minute Limit):** OpenMeshTak's setup token expires 15 minutes after the `core` container starts. To generate a fresh token anytime, run:
  ```bash
  cd ~/openmeshtak && sudo docker compose restart core && sleep 5 && sudo docker compose logs core 2>/dev/null | grep -oE "omtk_bootstrap_[A-Za-z0-9_-]+" | tail -n 1
  ```
  Copy the newly printed `omtk_bootstrap_...` string and submit it at `https://<YOUR-SERVER-IP>`.

### Check Sync Status, IP Address & Saved API Key
Run these commands to verify that `omt-mumble-sync` is active and has captured your API token:
```bash
sudo systemctl status omt-mumble-sync --no-pager -n 10
grep -E '"host"|"token"' /opt/omt-mumble-sync/config.json
```
