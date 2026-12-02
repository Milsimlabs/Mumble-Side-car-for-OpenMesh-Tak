# Mumble Side-Car and auto installer for OpenMeshTak

> **Note:** Very much a WIP done by AI 
it started as a docker side car to add mumble voice over IP to OpenMesh TAK, It then morphed in to a one touch installer for the pair to be installed on a free Goggle Cloud E-2 Micro VPS
> 
it handles the basic Cert so you are up and running with just the IP address and you can figger out domain, lets encrypt, and duck dns when you want to get rid of the accept the self-signed certificate warning and haveing to click  (**Advanced → Proceed**)
> 
currently  tested on Ubuntu 22.04 (orange pi zero 3) and Goggle Cloud "e2-micro" (Free Teir) VM




Automated Mumble voice server & zero-typing portal integration for **OpenMeshTak**.

* **Automatic Team Channels & ACLs:** Mirrors active OpenMeshTak events and team groups into isolated Mumble voice channels every 5 seconds.
* **Zero-Typing Mobile Join:** Injects a floating **Join Voice** button onto the OpenMeshTak home screen (`/`) that logs players straight into their assigned Mumble channel with one tap.
* **Works Everywhere:** Runs on a **Google Cloud Always-Free `e2-micro` (1 GB RAM)** VM, an **existing OpenMeshTak installation**, or **Raspberry Pi / Orange Pi SBCs on Ubuntu 22.04+**.

---

## Option A: Fresh Install on Google Cloud Always-Free `e2-micro`

### Step 1: Create Your Free Google Cloud `e2-micro` VM
1. Open the [Google Cloud Console](https://google.com) and go to **Compute Engine → VM instances → Create instance**.
2. Configure the instance to stay within Google Cloud's **Always Free** tier:
   * **Region:** `us-west1` (Oregon), `us-central1` (Iowa), or `us-east1` (South Carolina)
   * **Machine configuration:** Series **E2** → Machine type **`e2-micro`** (2 vCPU, 1 GB memory)
   * **Provisioning model:** **Standard** *(do not pick Spot)*
   * **Boot disk:** Default Debian or Ubuntu image, **Standard persistent disk** up to **30 GB**
   * **Firewall:** Check **Allow HTTP traffic** and **Allow HTTPS traffic**
3. Click **Create** and note your VM's **External IPv4 address** on the VM instances table (for example, `34.70.79.19`).
4. *(Recommended)* Go to **VPC network → IP addresses** and promote your VM's External IPv4 address from **Ephemeral** to **Static** (free while attached to a running `e2-micro` VM) so the IP never changes on reboot. Warning you get charged for the static ip if you stop/delete the VM and don't release the IP 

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

## How Players Join Mumble Voice (Zero-Typing Mobile Flow)

Players never need to type a server IP, port number, channel name, or Mumble password:

1. **Install a Mumble Client App:**
   * **Android:** Install **Mumla** (Google Play / F-Droid).
   * **iOS (iPhone/iPad):** Install **Mumble** (App Store).
   * **Windows / macOS / Linux:** Install **Mumble** desktop client.
2. **Assign Player to an Event & Team:**
   * In OpenMeshTak, make sure the **Event** is **Active**, a **Group / Team** exists, and the player is assigned to that **Group / Team** (with a callsign or username set).
3. **One-Tap Join from the Web Portal:**
   * The player logs into `https://<YOUR-SERVER-IP>` on their phone and stays on the main home screen (`/`).
   * Within 5 seconds, a green floating bar appears at the bottom of the screen displaying their **Callsign** and **Team Channel** with a **Join Voice** button.
   * Tapping **Join Voice** automatically opens Mumla/Mumble, logs in with their synced credentials, and drops them directly into their team's private voice channel.
   * *(First-time prompt)* When connecting to a self-signed IP server for the first time, tap **Accept / Yes** when Mumla/Mumble asks to trust the server certificate—it will remember the certificate automatically after that.
   * *(Tip)* Tap **`X`** on the floating bar to minimize it into a small **Voice** pill button while using the map, and tap **Voice** anytime to expand it again.

---

## FAQ: Do I Need a Domain Name, DuckDNS, or Let's Encrypt?

**No.** Everything runs directly on your raw IPv4 address (e.g., `https://34.70.79.19`) out of the box with **zero domain name, DuckDNS, or Let's Encrypt setup required**.

* **How HTTPS works without a domain:** The installer automatically generates a **10-year self-signed TLS certificate** (`/etc/caddy/cert.pem`) bound to port `443`.
* **What players experience on a raw IP address:**
  * **Web Portal:** Players see a one-time *"Your connection is not private"* warning on their first visit and tap **Advanced → Proceed**.
  * **Mumble Voice:** Players tap **Accept** once when Mumble prompts to trust the server certificate.
  * **ATAK / iTAK Data Packages:** Connect automatically with no extra prompts because OpenMeshTak embeds its own internal TAK server certificate inside the connection package.
* **When would you add a domain + Let's Encrypt?** Only if you want to remove the one-time browser certificate warning or allow mobile browsers to install the web portal as a standalone "Add to Home Screen" PWA icon.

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
---
## Beware that this is an entry level TAK server running on the edge of its resources

## Monitoring Server Health & Outbound Data (Google Cloud Observability)

You can track real-time CPU load and outbound bandwidth directly in Google Cloud without touching the command line:

1. Open the [Google Cloud Console](https://google.com) and go to **Compute Engine → VM instances**.
2. Click directly on your VM's name (for example, `openmeshtak1`).
3. Click the **Observability** tab at the top of the instance page:
   * **Network traffic (Bytes sent):** Shows your outbound internet egress rate in real time.
     * **Normal Idle Baseline:** **`~0.1 KiB/s`** (~6 MB/day) when no players are connected and your browser tabs are closed.
     * **Note on Open Browser / SSH Tabs:** Having the OpenMeshTak Web UI or a GCP browser SSH terminal open adds ~`20–40 KiB/s` while you are actively viewing it—close those tabs between events to drop back to `0.1 KiB/s`.
   * **CPU utilization:** Shows baseline burst usage on your `e2-micro`.
     * **Normal Idle Baseline:** **`7–8%`** CPU (the installer automatically disables `google-cloud-ops-agent` so background telemetry does not cause 10-minute CPU spikes or burn outbound data).
4. **Check Cumulative Monthly Usage:** To see exact total bytes billed or remaining in your free 1 GiB/month allowance, open the left navigation menu and go to **Billing → Reports** (filter or group by **SKU** to view *Network Internet Egress*).

### Preventing Mumble Scanner "Data Bleed"
Automated bots constantly scan the internet for default Mumble ports (`TCP/UDP 64738`). Left at stock settings, Mumble replies to every UDP status ping and keeps unauthenticated probe connections open, causing continuous outbound data "bleed" even when zero players are online.

* **Built-In Fix (Already Included):** The installer automatically sets `allowping=false`, `obfuscate=true`, `autobanAttempts=5`, and `autobanTime=3600` in `/etc/mumble/mumble-server.ini`—silencing public UDP pings and auto-banning any scanner IP for 1 hour after 5 failed probes.
* **Between Events:** If you leave your VM running between monthly games, verify your **Observability → Network traffic** baseline stays around **`0.1 KiB/s`** (or stop the VM in Google Cloud Console when not in use for **0.0 KiB/s**).

---
---

## How Much Data Does a Squad Use? (12-Hour Day, Default ATAK Rates)

Outbound server bandwidth does not grow linearly—it scales **exponentially (`N × (N - 1)`)** because every player sends their position and voice audio to every other player in the group.

If a single team of **5, 10, or 15 players** is the **only group on the server** for a **12-hour day** using **default ATAK reporting rates (`30s` stationary / `5s` moving = `5,040` reports/player)**, a `900 KB` mission Data Package, and normal Mumble PTT radio chatter (~10% active talk time):

| Single Group Size (Only Users on Server) | Teammates Each Player Sees | Outbound Position Packets | Position Traffic (`30s`/`5s`) | 900 KB Packages + Markers | Mumble Voice (PTT) | Total 12-Hr Outbound | Fits 1 GB Free Tier? |
| :--- | :--- | :--- | :--- | :--- | :--- | :--- | :--- |
| **5-Player Squad** | `4` | `100,800` | `~43 MB` | `~7 MB` | `~9 MB` | **`~59 MB`** | **Yes (~965 MB left)** |
| **10-Player Squad** | `9` | `453,600` | `~195 MB` | `~14 MB` | `~39 MB` | **`~248 MB`** | **Yes (~776 MB left)** |
| **15-Player Squad** | `14` | `1,058,400` | `~454 MB` | `~21 MB` | `~90 MB` | **`~565 MB`** | **Yes (~459 MB left)** |

* **Why this matters as events grow:** A single 5-player squad uses barely **~59 MB** all day, and one 15-player team uses **~565 MB**. Once you host **two 15-player teams (30 players)**—or run multiple events in the same month—default ATAK settings push you over Google Cloud's **1 GB/month** free outbound allowance unless you apply the data-saving settings below.

## Data Conservation & GCP Free-Tier Bandwidth Guide (12-Hour Event Example)

> **Warning — Watch Your Outbound Data (and What Overages Cost):** Google Cloud's Always-Free `e2-micro` tier includes **1 GiB/month of outbound network egress** (inbound traffic from players to the server is always free). If you leave default fast reporting rates on, broadcast all players to every device, or push multi-megabyte map tiles through the server, **you can blow through your free 1 GiB allowance in a single afternoon**. 
At current Google Cloud pricing (US regions, Premium Tier), any outbound data beyond your free 1 GiB costs **\$0.12 per GiB** (~12¢ per GB—see [Google Cloud VPC Network Pricing](https://google.com)), so even a heavy weekend event only costs pennies if you go over, while following the settings below keeps a full 12-hour milsim day around **~373 MB** (~37% of your free monthly quota).
>
> **Pro Tip — Set a \$5 Billing Budget Alert:** While a busy event might only cost a few cents to a couple of dollars in overages, an unprotected server that gets compromised and abused for spam or traffic relays can get expensive fast. In Google Cloud Console, go to **Billing → Budgets & alerts → Create budget**, set a low monthly threshold (e.g., **\$5.00** with alerts at 50%, 90%, and 100%), and connect your email so you are notified immediately if traffic ever spikes unexpectedly.

### 1. Push Dynamic Reporting Settings via OpenMeshTak Event TAK Settings
Configure these reporting intervals directly inside your event so players automatically receive them when they download the event Data Package:
1. Open the **OpenMeshTak Web UI** → select your **Event** → open **TAK Settings / Client Preferences** (or **Settings → TAK Server**).
2. Set the **Location / Position Reporting** parameters to:
   * **Reporting Strategy:** **`Dynamic`**
   * **Stationary Reporting Rate:** **`180 seconds`** (3 minutes while stationary—such as during **check-in, safety briefs, bleed-out timers, or holding a FOB/objective**)
   * **Moving Reporting Rate:** **`30 seconds`** (updates every 30s while actively moving)
   * **Stale / Timeout:** **`5 minutes`** (`300 seconds` — keeps teammates visible on the map between 180s stationary check-ins without greying out)
3. Save the settings before players download their event connection package.
   *(Manual player fallback if needed: **ATAK → Settings → Network Preferences → Position Reporting** → set **Dynamic**, Stationary `180s`, Moving `30s`, Stale `5m`.)*

### 2. Isolate Opposing Sides (Cuts Position Data in Half)
Configuring teams so **Blue Force** and **Red Force** only see their own side both prevents screen-peeking and **cuts outbound position traffic by ~50%** (each player receives updates from **14 teammates** instead of **29 total players**):
1. In your **OpenMeshTak Event**, go to **Groups / Teams** and create separate groups for each side (e.g., `Blue Force` and `Red Force`, or squad sub-groups).
2. Set group visibility / TAK channel isolation so each group only routes CoT traffic to its own side (and does not bridge opposing sides together).
3. Assign each player to their side's **Group / Team** before they download their event Data Package. *(Bonus: Your Mumble voice channels automatically mirror these exact isolated groups.)*

### 3. Turn Off the TAK Server Between Events
* **Between game days or during the week:** Open OpenMeshTak Web UI → **TAK Server Settings** and toggle **TAK Server Disabled** (or stop the VM in Google Cloud Console when no event is scheduled) so idle keep-alive packets and background polling consume **0 MB** of outbound data this is to stop players who stay connected to the server pre/post game from draining resorces  . *(Also tell players to pre-download offline map tiles on home Wi-Fi—never, host large map tile packs on your `e2-micro` server.)*

### 4. Worked Bandwidth Budget: 12-Hour Event (30 Players, 15 vs. 15 Isolated Sides)
* **Scenario:**
  * **30 total players** (**15 Blue** vs. **15 Red**), isolated by side so opposing teams **cannot see each other**.
  * **1 mission Data Package** (**`900 KB`**) containing field boundaries, control points, and FOB markers downloaded once per player at check-in.
  * **12 hours** of event time using **Dynamic reporting** (`180s` stationary / `30s` moving — averaging ~6 hours moving and ~6 hours stationary across check-in, safety brief, bleed-out timers, and holding positions = **`840` position reports per player**).
* **Outbound Data Calculation (Server → Players):**
  1. **Initial Data Package Download (30 players × 900 KB):** `~27 MB`
  2. **Dynamic Position Reports (CoT PLI):** Each player only receives updates from the **14 teammates** on their own side (`840` reports × `14` teammates × `30` players = `352,800` outbound CoT packets). At `~450 bytes` per compressed TLS CoT packet, total position traffic is **`~151 MB`** *(vs. `~313 MB` if all 30 players saw each other)*.
  3. **Control Point / FOB / Boundary Updates & Web Portal Check-Ins:** `~15 MB`
  4. **Mumble Voice Audio (30 players, 15 per channel):** Mumble only transmits audio when someone keys PTT—never dead air. At ~`30 kbps` (Opus) with ~10% active radio chatter per channel over 12 hours (`~1.2 hours` of active speech relayed to 14 listeners per channel): `~180 MB`.
* **Total 12-Hour Outbound Data:** **`~373 MB` total** (~`12.4 MB` per player for the entire 12-hour day)—leaving over **625 MB of free headroom** inside Google Cloud's 1 GB/month Always-Free limit.


### 5. What Happens If You Leave ATAK's Default Reporting Rates (`30s` Stationary / `5s` Moving)?
Leaving ATAK's stock Dynamic defaults (**`30 seconds` stationary / `5 seconds` moving**) generates **6× more position reports** (`5,040` reports per player instead of `840` over the same 12-hour day) and blows right past Google Cloud's 1 GB free monthly allowance in a single event:

* **With Isolated Sides (15 vs. 15 — 14 teammates per player):**
  * **Position Traffic (CoT PLI):** `5,040` reports × `14` teammates × `30` players = `2,116,800` outbound packets ≈ **`~908 MB`** just for position dots.
  * **Total 12-Hour Outbound Data (including 27 MB packages + 15 MB markers + 180 MB Mumble):** **`~1,130 MB` (~1.13 GB)** — exceeding the entire 1 GB monthly free tier on Day 1.
* **Without Side Isolation (All 30 Players See Everyone — 29 others per player):**
  * **Position Traffic (CoT PLI):** `5,040` reports × `29` others × `30` players = `4,384,800` outbound packets ≈ **`~1,882 MB`**.
  * **Total 12-Hour Outbound Data:** **`~2,104 MB` (~2.10 GB)** — more than **double** the free monthly allowance in a single 12-hour day.

| Configuration (30 Players, 12 Hours) | Position Reports / Player | Position Traffic | Total Outbound Data | Fits 1 GB Free Tier? |
| :--- | :--- | :--- | :--- | :--- |
| **Recommended (`180s` / `30s`, Isolated Sides)** | `840` | `~151 MB` | **`~373 MB`** | **Yes (625 MB left)** |
| **Default ATAK (`30s` / `5s`, Isolated Sides)** | `5,040` | `~908 MB` | **`~1,130 MB`** | **No (Over by ~130 MB)** |
| **Default ATAK (`30s` / `5s`, All Visible)** | `5,040` | `~1,882 MB` | **`~2,104 MB`** | **No (Over by ~1.1 GB)** |

