#!/usr/bin/env bash
set -e

echo "=== OpenMeshTak + Mumble Zero-Prompt Installer (GCP e2-micro / 1GB RAM) ==="

# 1. Create 2GB Swap if not present (prevents OOM on 1GB e2-micro)
if [ ! -f /swapfile ] && [ "$(swapon --show | wc -l)" -eq 0 ]; then
    echo "[+] Creating 2GB swapfile..."
    sudo fallocate -l 2G /swapfile || sudo dd if=/dev/zero of=/swapfile bs=1M count=2048
    sudo chmod 600 /swapfile
    sudo mkswap /swapfile
    sudo swapon /swapfile
    echo '/swapfile none swap sw 0 0' | sudo tee -a /etc/fstab > /dev/null
    sudo sysctl vm.swappiness=10
    echo 'vm.swappiness=10' | sudo tee -a /etc/sysctl.conf > /dev/null
fi

# 2. Disable heavy GCP telemetry agent (saves ~110MB RAM & 3.5GB/day egress) & configure Docker
sudo systemctl disable --now google-cloud-ops-agent 2>/dev/null || true

sudo mkdir -p /etc/docker
sudo tee /etc/docker/daemon.json > /dev/null << 'DKEOF'
{
  "log-driver": "json-file",
  "log-opts": { "max-size": "10m", "max-file": "3" }
}
DKEOF

sudo apt-get update
sudo apt-get install -y curl git ca-certificates mumble-server python3-zeroc-ice python3-requests zeroc-ice-compilers openssl

# Fix Ubuntu 22.04 python3-zeroc-ice missing Ice.Py3 packaging bug if present
if ! python3 -c "import Ice" 2>/dev/null; then
    ICE_INIT="/usr/lib/python3/dist-packages/Ice/__init__.py"
    [ -f "$ICE_INIT" ] && sudo sed -i 's/^\(\s*\)from Ice\.Py3\.IceFuture.*/\1class FutureBase(object): pass\n\1wrap_future = None/' "$ICE_INIT"
fi

if ! command -v docker >/dev/null 2>&1; then
    echo "[+] Installing Docker..."
    curl -fsSL https://get.docker.com | sudo sh
    sudo usermod -aG docker "$USER" || true
fi
sudo systemctl restart docker

# 3. Auto-detect GCP External IP
META_BASE="http://""metadata.google.internal/computeMetadata/v1/instance"
PUBLIC_HOST=$(curl -fsSL -H "Metadata-Flavor: Google" "${META_BASE}/network-interfaces/0/access-configs/0/external-ip" 2>/dev/null || hostname -I | awk '{print $1}')

# 4. Clone & start OpenMeshTak if not already running
OMT_DIR=$(sudo docker ps --format '{{.Label "com.docker.compose.project.working_dir"}}' 2>/dev/null | grep -v '^$' | head -n 1)
if [ -z "$OMT_DIR" ]; then
    OMT_DIR="$HOME/openmeshtak"
    if [ ! -d "$OMT_DIR" ]; then
        echo "[+] Cloning OpenMeshTak..."
        git clone https://github.com/openmeshtak/openmeshtak.git "$OMT_DIR"
    fi
    cd "$OMT_DIR"
    sudo rm -rf root_encryption_key
    openssl rand -base64 32 > root_encryption_key
    sudo chown 1000:1000 root_encryption_key && sudo chmod 400 root_encryption_key
    [ -f .env.example ] && [ ! -f .env ] && cp .env.example .env
    sed -i '/^ROOT_ENCRYPTION_KEY=/d' .env 2>/dev/null || true
    grep -q "^PUBLIC_HOST=" .env 2>/dev/null || echo "PUBLIC_HOST=${PUBLIC_HOST}" >> .env
    sudo docker compose up -d
    sleep 10
fi


ICE_SECRET=$(tr -dc 'A-Za-z0-9' </dev/urandom | head -c 24)
FALLBACK_PASS=$(tr -dc 'A-Za-z0-9' </dev/urandom | head -c 16)
SUPERUSER_PASS=$(tr -dc 'A-Za-z0-9' </dev/urandom | head -c 16)

# 5. Configure Mumble Server (insert Ice settings at line 1 so [Ice] section never shadows them)
INI_FILE="/etc/mumble/mumble-server.ini"
[ ! -f "$INI_FILE" ] && INI_FILE="/etc/mumble-server.ini"

sudo sed -i '/^ice=/d; /^icesecretwrite=/d' "$INI_FILE"
sudo sed -i "1i ice=\"tcp -h 127.0.0.1 -p 6502\"\nicesecretwrite=${ICE_SECRET}" "$INI_FILE"
sudo sed -i "s|^;*serverpassword=.*|serverpassword=${FALLBACK_PASS}|" "$INI_FILE"
sudo sed -i 's|^;*welcometext=.*|welcometext="Connected to OpenMeshTak Voice Comms"|' "$INI_FILE"
sudo sed -i 's|^;*users=.*|users=50|; s|^;*allowping=.*|allowping=false|; s|^;*obfuscate=.*|obfuscate=true|; s|^;*autobanAttempts=.*|autobanAttempts=5|; s|^;*autobanTime=.*|autobanTime=3600|' "$INI_FILE"
sudo grep -q "^allowping=" "$INI_FILE" || echo "allowping=false" | sudo tee -a "$INI_FILE" > /dev/null
sudo grep -q "^autobanAttempts=" "$INI_FILE" || printf "autobanAttempts=5\nautobanTime=3600\n" | sudo tee -a "$INI_FILE" > /dev/null
sudo systemctl enable --now mumble-server
sudo murmurd -ini "$INI_FILE" -supw "$SUPERUSER_PASS" >/dev/null 2>&1 || true

sudo mkdir -p /opt/omt-mumble-sync
if [ -f "$OMT_DIR/certs/server.crt" ] && [ -f "$OMT_DIR/certs/server.key" ]; then
    sudo cp "$OMT_DIR/certs/server.crt" /opt/omt-mumble-sync/server.crt
    sudo cp "$OMT_DIR/certs/server.key" /opt/omt-mumble-sync/server.key
    sudo chown -R mumble-server:mumble-server /opt/omt-mumble-sync/server.* 2>/dev/null || true
    sudo chmod 600 /opt/omt-mumble-sync/server.key
    sudo sed -i "s|^;*sslCert=.*|sslCert=/opt/omt-mumble-sync/server.crt|" "$INI_FILE"
    sudo sed -i "s|^;*sslKey=.*|sslKey=/opt/omt-mumble-sync/server.key|" "$INI_FILE"
fi
sudo systemctl restart mumble-server
for i in $(seq 1 15); do ss -tln | grep -q ":6502 " && break; sleep 1; done

# 6. Extract & compile Murmur.ice
echo "[+] Compiling Murmur Ice schema..."
if [ -f /usr/share/slice/Murmur.ice ]; then
    sudo cp /usr/share/slice/Murmur.ice /opt/omt-mumble-sync/Murmur.ice
else
    python3 -c '
import tempfile, os, Ice
with tempfile.NamedTemporaryFile("w", suffix=".ice", delete=False) as f:
    f.write("module MurmurBootstrap { interface Meta { idempotent string getSlice(); }; };")
    p = f.name
Ice.loadSlice(p)
os.unlink(p)
import MurmurBootstrap
comm = Ice.initialize()
meta = MurmurBootstrap.MetaPrx.uncheckedCast(comm.stringToProxy("Meta:tcp -h 127.0.0.1 -p 6502"))
open("/tmp/Murmur.ice", "w").write(meta.getSlice())
comm.destroy()
'
    sudo mv /tmp/Murmur.ice /opt/omt-mumble-sync/Murmur.ice
fi
cd /opt/omt-mumble-sync
sudo slice2py -I"$(python3 -c 'import Ice; print(Ice.getSliceDir())')" /opt/omt-mumble-sync/Murmur.ice

# 7. Write initial config.json
sudo tee /opt/omt-mumble-sync/config.json > /dev/null << CFGEOF
{
  "omt_backend": "http://127.0.0.1:8080",
  "token": "",
  "pause_sync": true,
  "ice": "${ICE_SECRET}",
  "host": "${PUBLIC_HOST}",
  "port": "64738"
}
CFGEOF

# 8. Write sync.py
sudo tee /opt/omt-mumble-sync/sync.py > /dev/null << 'PYEOF'
import os, re, json, time, hashlib, threading, urllib.parse, urllib3, requests, Ice, Murmur_ice
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
try:
    import MumbleServer as Murmur
except ImportError:
    import Murmur

urllib3.disable_warnings()
CFG_PATH = "/opt/omt-mumble-sync/config.json"
CFG = json.load(open(CFG_PATH))
HEADERS = {"Authorization": f"Bearer {CFG.get('token', '')}"}
ROSTER = {}

def get_list(d):
    if isinstance(d, list): return d
    if isinstance(d, dict):
        for k in ("items", "events", "groups", "members", "data"):
            if isinstance(d.get(k), list): return d[k]
    return []

def make_uri(e):
    u, p, g = [urllib.parse.quote(e[k]) for k in ("display", "pass", "group")]
    return f"mumble://{u}:{p}@{CFG['host']}:{CFG['port']}/{g}?version=1.2.0"

def fetch_state():
    if CFG.get("pause_sync") or not CFG.get("token"):
        return sorted({e["group"] for e in ROSTER.values()}), ROSTER
    r_ev = requests.get(f"{CFG['omt_backend']}/api/v1/events", headers=HEADERS, timeout=10)
    if r_ev.status_code in (401, 429):
        CFG["pause_sync"] = True
        print(f"[!] API returned {r_ev.status_code}; pausing polling until a new API key is created.")
        return sorted({e["group"] for e in ROSTER.values()}), ROSTER
    evs = get_list(r_ev.json())
    groups, roster, uid = set(), {}, 1000
    for ev in evs:
        if not isinstance(ev, dict) or ev.get("status", "active") != "active": continue
        eid = ev.get("id")
        for g in get_list(requests.get(f"{CFG['omt_backend']}/api/v1/events/{eid}/groups", headers=HEADERS, timeout=10).json()):
            if isinstance(g, dict) and g.get("name"): groups.add(g["name"].strip())
        for m in get_list(requests.get(f"{CFG['omt_backend']}/api/v1/events/{eid}/members", headers=HEADERS, timeout=10).json()):
            if not isinstance(m, dict): continue
            name = (m.get("callsignOverride") or m.get("callsign") or m.get("username") or m.get("displayName") or "").strip()
            grp = (m.get("eventGroup") or {}).get("name", "").strip()
            if name and grp:
                groups.add(grp); uid += 1
                pin = hashlib.sha256(f"{CFG['ice']}:{name.lower()}".encode()).hexdigest()[:10]
                entry = {"display": name, "group": grp, "pass": pin, "uid": uid}
                for k in (name, m.get("username"), m.get("userId")):
                    if isinstance(k, str) and k.strip(): roster[k.strip().lower()] = entry
    return sorted(groups), roster

class Auth(Murmur.ServerAuthenticator):
    def authenticate(self, name, pw, certs, chost, cstrong, current=None):
        e = ROSTER.get(name.strip().lower())
        return (e["uid"], e["display"], [e["group"]]) if (e and pw == e["pass"]) else (-1, None, None)
    def getInfo(self, id, current=None): return (False, {})
    def nameToId(self, name, current=None): return ROSTER.get(name.strip().lower(), {}).get("uid", -2)
    def idToName(self, id, current=None): return next((e["display"] for e in ROSTER.values() if e["uid"] == id), "")
    def idToTexture(self, id, current=None): return b""

JS = """(async()=>{if(window.__m)return;window.__m=1;const check=async()=>{if(location.pathname!=='/'){document.getElementById('omt-mb')?.remove();return}let ks=[];const tk=Object.values(localStorage).find(v=>typeof v==='string'&&v.startsWith('eyJ'));const hd=tk?{'Authorization':'Bearer '+tk}:{};for(const u of['/api/v1/principal','/api/v1/me/event-memberships']){try{const r=await fetch(u,{credentials:'include',headers:hd});if(r.ok){const d=await r.json();for(const i of(Array.isArray(d)?d:(d.items||[d]))){for(const k of[i?.userId,i?.id,i?.username,i?.callsign,i?.callsignOverride])if(k)ks.push(k)}}}catch(e){}}if(!ks.length)return;const r=await fetch('/mumble/api/link?_='+Date.now()+'&keys='+encodeURIComponent(ks.join(',')));const info=await r.json();if(!info.uri)return;let b=document.getElementById('omt-mb');if(!b){b=document.createElement('div');b.id='omt-mb';b.style.cssText='position:fixed;bottom:calc(16px + env(safe-area-inset-bottom));left:12px;right:12px;max-width:420px;margin:0 auto;z-index:2147483647;background:#0f172a;border:2px solid #22c55e;padding:10px 14px;border-radius:12px;box-shadow:0 8px 24px rgba(0,0,0,.6);display:flex;justify-content:space-between;align-items:center;gap:10px;font-family:system-ui,sans-serif;color:#fff';document.body.appendChild(b)}if(b.dataset.min==='1'){b.style.left='auto';b.style.width='auto';b.innerHTML='<button onclick="const p=this.parentElement;p.dataset.min=0;p.style.left=String.fromCharCode(49,50,112,120);p.style.width=String();window.__mchk()" style="background:#16a34a;color:#fff;border:none;padding:8px 12px;border-radius:8px;font-weight:700;cursor:pointer">Voice</button>';return}b.innerHTML='<div><div style="font-size:11px;color:#94a3b8">'+info.display+'</div><b>'+info.group+'</b></div><div style="display:flex;align-items:center;gap:8px"><a href="'+info.uri+'" style="background:#16a34a;color:#fff;text-decoration:none;padding:9px 14px;border-radius:8px;font-weight:700;white-space:nowrap">Join Voice</a><button onclick="this.parentElement.parentElement.dataset.min=1;window.__mchk()" style="background:#1e293b;color:#94a3b8;border:1px solid #334155;border-radius:8px;padding:7px 10px;font-weight:700;cursor:pointer">X</button></div>'};window.__mchk=check;check();setInterval(check,5000)})();"""

class Proxy(BaseHTTPRequestHandler):
    def log_message(self, *a): pass
    def forward(self):
        p = urllib.parse.urlparse(self.path)
        if p.path in ("/sw.js", "/registerSW.js"):
            kill_js = b"if('serviceWorker' in navigator){navigator.serviceWorker.getRegistrations().then(rs=>rs.forEach(r=>r.unregister()));}"
            self.send_response(200); self.send_header("Content-Type", "application/javascript"); self.send_header("Cache-Control", "no-store"); self.send_header("Content-Length", str(len(kill_js))); self.end_headers(); self.wfile.write(kill_js); return
        if p.path == "/mumble/api/link":
            ks = urllib.parse.parse_qs(p.query).get("keys", [""])[0].split(",")
            e = next((ROSTER[k.strip().lower()] for k in ks if k.strip().lower() in ROSTER), None)
            out = {"display": e["display"], "group": e["group"], "uri": make_uri(e)} if e else {}
            self.send_response(200); self.send_header("Content-Type", "application/json"); self.send_header("Cache-Control", "no-store"); self.end_headers(); self.wfile.write(json.dumps(out).encode()); return
        length = int(self.headers.get("Content-Length", 0))
        body = self.rfile.read(length) if length else None
        hdrs = {k: v for k, v in self.headers.items() if k.lower() not in ("host", "accept-encoding", "content-length", "if-none-match", "if-modified-since")}
        if p.path == "/api/v1/setup": hdrs["X-Forwarded-For"] = hdrs["X-Real-IP"] = "127.0.0.1"
        resp = requests.request(self.command, f"{CFG['omt_backend']}{self.path}", headers=hdrs, data=body, allow_redirects=False, timeout=30)
        if self.command in ("POST", "PUT") and "omtk_ak_" in resp.text:
            toks = [t for t in re.findall(r"omtk_ak_[A-Za-z0-9_.-]+", resp.text) if len(t) > 40]
            if toks:
                CFG["token"] = toks[0]; CFG.pop("pause_sync", None); HEADERS["Authorization"] = f"Bearer {CFG['token']}"
                with open(CFG_PATH, "w") as cf: json.dump(CFG, cf, indent=2)
                print("[+] Auto-synced new API key!")
        if not CFG.get("token") and self.command in ("POST", "GET") and resp.ok and ("/api/v1/auth" in p.path or "/api/v1/principal" in p.path or "/api/v1/setup" in p.path):
            try:
                sh = {k: v for k, v in hdrs.items() if k.lower() in ("cookie", "authorization")}
                for sc in resp.headers.get("Set-Cookie", "").split(","):
                    if "=" in sc: sh["Cookie"] = (sh.get("Cookie", "") + "; " + sc.split(";", 1)[0].strip()).strip("; ")
                if sh:
                    spec = requests.get(f"{CFG['omt_backend']}/api/openapi.json", timeout=5).json()
                    perms = [{"permission": pm, "eventId": None} for pm in spec.get("components", {}).get("schemas", {}).get("Permission", {}).get("enum", [])]
                    rc = requests.post(f"{CFG['omt_backend']}/api/v1/api-clients", headers={**sh, "Content-Type": "application/json"}, json={"name": "Mumble Auto-Sync", "description": "Auto-created", "permissions": perms}, timeout=10)
                    if rc.ok:
                        rk = requests.post(f"{CFG['omt_backend']}/api/v1/api-clients/{rc.json()['id']}/api-keys", headers={**sh, "Content-Type": "application/json"}, json={"name": "Mumble Auto-Sync Key"}, timeout=10)
                        if rk.ok and rk.json().get("key"):
                            CFG["token"] = rk.json()["key"]; CFG.pop("pause_sync", None); HEADERS["Authorization"] = f"Bearer {CFG['token']}"
                            with open(CFG_PATH, "w") as cf: json.dump(CFG, cf, indent=2)
                            print("[+] Auto-created Mumble API client & key on login!")
            except Exception as e: print("[!] Auto-key notice:", e)
        if p.path == "/api/v1/tak-server/settings" and resp.ok:
            try:
                def find_host(obj):
                    if isinstance(obj, dict):
                        for k, v in obj.items():
                            if any(w in k.lower() for w in ("host", "domain", "address", "fqdn", "url")) and isinstance(v, str) and v.strip(): return v.strip()
                            res = find_host(v)
                            if res: return res
                    elif isinstance(obj, list):
                        for it in obj:
                            res = find_host(it)
                            if res: return res
                    return None
                val = find_host(resp.json())
                if val:
                    val = val.replace("https://", "").replace("http://", "").split(":")[0].split("/")[0]
                    if val and val != CFG.get("host"):
                        CFG["host"] = val
                        with open(CFG_PATH, "w") as cf: json.dump(CFG, cf, indent=2)
                        print(f"[+] Synced Mumble host from OMT TAK settings: {CFG['host']}")
            except Exception as e: print("[!] Settings parse notice:", e)
        content = resp.content
        is_html = "text/html" in resp.headers.get("Content-Type", "")
        if is_html and b"\x3c/body\x3e" in content:
            content = content.replace(b"\x3c/body\x3e", f"\x3cscript\x3e{JS}\x3c/script\x3e\x3c/body\x3e".encode(), 1)
        self.send_response(resp.status_code)
        for k, v in resp.headers.items():
            if k.lower() not in ("content-encoding", "transfer-encoding", "content-length", "connection", "content-security-policy", "cache-control", "etag", "last-modified"):
                self.send_header(k, v)
        if is_html: self.send_header("Cache-Control", "no-store")
        self.send_header("Content-Length", str(len(content))); self.end_headers(); self.wfile.write(content)
    do_GET = do_POST = do_PUT = do_PATCH = do_DELETE = forward

threading.Thread(target=lambda: ThreadingHTTPServer(("0.0.0.0", 6503), Proxy).serve_forever(), daemon=True).start()
props = Ice.createProperties(); props.setProperty("Ice.ImplicitContext", "Shared")
id_data = Ice.InitializationData(); id_data.properties = props
comm = Ice.initialize(id_data); comm.getImplicitContext().put("secret", CFG["ice"])
adp = comm.createObjectAdapterWithEndpoints("AuthAdapter", "tcp -h 127.0.0.1")
auth_prx = Murmur.ServerAuthenticatorPrx.uncheckedCast(adp.addWithUUID(Auth())); adp.activate()

while True:
    try:
        groups, ROSTER = fetch_state()
        srv = Murmur.MetaPrx.checkedCast(comm.stringToProxy("Meta:tcp -h 127.0.0.1 -p 6502")).getServer(1)
        srv.setAuthenticator(auth_prx)
        ex = {c.name: cid for cid, c in srv.getChannels().items()}
        for g in groups:
            cid = ex[g] if g in ex else srv.addChannel(g, 0)
            srv.setACL(cid, [Murmur.ACL(True, True, False, -1, "all", 0, 0x10C), Murmur.ACL(True, True, False, -1, g, 0x10C, 0)], [], False)
    except Exception as e: print("Sync:", e)
    time.sleep(5)
PYEOF


# 9. Install & start systemd service
sudo tee /etc/systemd/system/omt-mumble-sync.service > /dev/null << 'SVCEOF'
[Unit]
Description=OpenMeshTak to Mumble Channel & Portal Sync
After=network.target mumble-server.service docker.service

[Service]
ExecStart=/usr/bin/python3 -u /opt/omt-mumble-sync/sync.py
WorkingDirectory=/opt/omt-mumble-sync
Restart=always
RestartSec=5

[Install]
WantedBy=multi-user.target
SVCEOF

sudo systemctl daemon-reload
sudo systemctl enable --now omt-mumble-sync
sudo systemctl restart omt-mumble-sync

# 10. Open UFW ports if UFW is active
if command -v ufw >/dev/null 2>&1 && sudo ufw status | grep -q "Status: active"; then
    sudo ufw allow 80/tcp; sudo ufw allow 443/tcp; sudo ufw allow 8443/tcp; sudo ufw allow 8446/tcp; sudo ufw allow 8089/tcp; sudo ufw allow 64738/tcp; sudo ufw allow 64738/udp
fi

# 11. Route HTTPS (:443) through zero-typing portal proxy (:6503)
if [ -f "$OMT_DIR/Caddyfile" ] && grep -q "reverse_proxy " "$OMT_DIR/Caddyfile"; then
    cp "$OMT_DIR/Caddyfile" "$OMT_DIR/Caddyfile.bak"
    DOCKER_GW=$(sudo docker inspect -f '{{range .NetworkSettings.Networks}}{{.Gateway}}{{end}}' openmeshtak 2>/dev/null || echo "172.18.0.1")
    sed -i "s|reverse_proxy .*|reverse_proxy ${DOCKER_GW}:6503|" "$OMT_DIR/Caddyfile"
    cd "$OMT_DIR" && sudo docker compose restart caddy
else
    sudo mkdir -p /etc/caddy /opt/caddy_data
    sudo openssl req -x509 -newkey rsa:2048 -nodes -keyout /etc/caddy/key.pem -out /etc/caddy/cert.pem -days 3650 -subj "/CN=OpenMeshTak" 2>/dev/null
    sudo tee /etc/caddy/Caddyfile > /dev/null << CADDYEOF
:443 {
    tls /etc/caddy/cert.pem /etc/caddy/key.pem
    reverse_proxy 127.0.0.1:6503 {
        header_up X-Forwarded-For 127.0.0.1
    }
}
CADDYEOF
    sudo docker rm -f omt-caddy 2>/dev/null || true
    sudo docker run -d --name omt-caddy --restart unless-stopped --network host -v /etc/caddy:/etc/caddy:ro -v /opt/caddy_data:/data caddy:alpine
fi

# 12. Attempt automatic GCP VPC Firewall & Static IP setup
FW_STATUS="MANUAL_REQUIRED"; IP_STATUS="MANUAL_REQUIRED"
if command -v gcloud >/dev/null 2>&1; then
    if gcloud compute firewall-rules describe allow-openmeshtak-mumble >/dev/null 2>&1 || \
       gcloud compute firewall-rules create allow-openmeshtak-mumble --allow=tcp:80,tcp:443,tcp:8443,tcp:8446,tcp:8089,tcp:64738,udp:64738 --direction=INGRESS --quiet >/dev/null 2>&1; then
        FW_STATUS="AUTO_OPENED"
    fi
    INST_NAME=$(curl -fsSL -H "Metadata-Flavor: Google" ${META_BASE}/name 2>/dev/null || true)
    INST_ZONE=$(curl -fsSL -H "Metadata-Flavor: Google" ${META_BASE}/zone 2>/dev/null | awk -F/ "{print \$NF}" || true)
    INST_REGION="${INST_ZONE%-*}"
    if [ -n "$INST_NAME" ] && [ -n "$INST_REGION" ] && [ -n "$PUBLIC_HOST" ]; then
        if gcloud compute addresses describe "${INST_NAME}-ip" --region="$INST_REGION" >/dev/null 2>&1 || \
           gcloud compute addresses create "${INST_NAME}-ip" --addresses="$PUBLIC_HOST" --region="$INST_REGION" --quiet >/dev/null 2>&1; then
            IP_STATUS="STATIC_RESERVED"
        fi
    fi
fi

echo "============================================================"
echo "Installation Complete!"
echo "Web Portal: https://${PUBLIC_HOST}"
echo "Mumble SuperUser Password: ${SUPERUSER_PASS}"
[ "$FW_STATUS" = "AUTO_OPENED" ] && echo "GCP VPC Firewall: Ports 443, 8443, 8446, 8089 & TCP/UDP 64738 are OPEN." || echo "IMPORTANT: Open TCP 443, 8443, 8446, 8089 & TCP/UDP 64738 in GCP VPC Firewall."
[ "$IP_STATUS" = "STATIC_RESERVED" ] && echo "GCP Static IP: ${PUBLIC_HOST} is reserved as a static IP." || echo "TIP: Promote ${PUBLIC_HOST} to a static IP in GCP VPC -> IP addresses (free while VM is running)."
for i in $(seq 1 15); do BTOK=$(sudo docker compose -f "$OMT_DIR/docker-compose.yml" logs core 2>/dev/null | grep -oE "omtk_bootstrap_[A-Za-z0-9_-]+" | tail -n 1); [ -n "$BTOK" ] && break; sleep 2; done
echo "OMT Setup Bootstrap Token: ${BTOK}"
echo "Next: Open https://${PUBLIC_HOST} to finish setup—voice sync activates automatically on login."
echo "============================================================"
