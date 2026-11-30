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

# 2. Configure Docker log rotation & install packages
sudo mkdir -p /etc/docker
sudo tee /etc/docker/daemon.json > /dev/null << 'DKEOF'
{
  "log-driver": "json-file",
  "log-opts": { "max-size": "10m", "max-file": "3" }
}
DKEOF

sudo apt-get update
sudo apt-get install -y curl git ca-certificates mumble-server python3-zeroc-ice python3-requests zeroc-ice-compilers

if ! command -v docker >/dev/null 2>&1; then
    echo "[+] Installing Docker..."
    curl -fsSL https://get.docker.com | sudo sh
    sudo usermod -aG docker "$USER" || true
fi
sudo systemctl restart docker

# 3. Clone & start OpenMeshTak if not already running
OMT_DIR=$(sudo docker ps --format '{{.Label "com.docker.compose.project.working_dir"}}' 2>/dev/null | grep -v '^$' | head -n 1)
if [ -z "$OMT_DIR" ]; then
    OMT_DIR="$HOME/openmeshtak"
    if [ ! -d "$OMT_DIR" ]; then
        echo "[+] Cloning OpenMeshTak..."
        git clone https://github.com/openmeshtak/openmeshtak.git "$OMT_DIR"
    fi
    cd "$OMT_DIR"
    [ -f .env.example ] && [ ! -f .env ] && cp .env.example .env
    grep -q "^ROOT_ENCRYPTION_KEY=" .env 2>/dev/null || echo "ROOT_ENCRYPTION_KEY=$(openssl rand -base64 32)" >> .env
    grep -q "^PUBLIC_HOST=" .env 2>/dev/null || echo "PUBLIC_HOST=$(curl -fsSL -H \"Metadata-Flavor: Google\" http://metadata.google.internal/computeMetadata/v1/instance/network-interfaces/0/access-configs/0/external-ip 2>/dev/null || curl -fsSL https://api.ipify.org 2>/dev/null || hostname -I | awk '{print $1}')" >> .env
    sudo docker compose up -d
    sleep 10
fi

OMT_IP=$(sudo docker inspect -f '{{range .NetworkSettings.Networks}}{{.IPAddress}}{{end}}' openmeshtak 2>/dev/null || echo "172.18.0.2")
DOCKER_GW=$(sudo docker inspect -f '{{range .NetworkSettings.Networks}}{{.Gateway}}{{end}}' openmeshtak 2>/dev/null || echo "172.18.0.1")

# 4. Auto-detect GCP External IP
META_BASE="http://""metadata.google.internal/computeMetadata/v1/instance"
PUBLIC_HOST=$(curl -fsSL -H "Metadata-Flavor: Google" "${META_BASE}/network-interfaces/0/access-configs/0/external-ip" 2>/dev/null || curl -fsSL https://api.ipify.org 2>/dev/null || hostname -I | awk '{print $1}')

ICE_SECRET=$(tr -dc 'A-Za-z0-9' </dev/urandom | head -c 24)
FALLBACK_PASS=$(tr -dc 'A-Za-z0-9' </dev/urandom | head -c 16)
SUPERUSER_PASS=$(tr -dc 'A-Za-z0-9' </dev/urandom | head -c 16)

# 5. Configure Mumble Server
INI_FILE="/etc/mumble/mumble-server.ini"
[ ! -f "$INI_FILE" ] && INI_FILE="/etc/mumble-server.ini"

sudo sed -i 's|^;*ice=.*|ice="tcp -h 127.0.0.1 -p 6502"|' "$INI_FILE"
sudo sed -i "s|^;*icesecretwrite=.*|icesecretwrite=${ICE_SECRET}|" "$INI_FILE"
sudo sed -i "s|^;*serverpassword=.*|serverpassword=${FALLBACK_PASS}|" "$INI_FILE"
sudo sed -i 's|^;*welcometext=.*|welcometext="Connected to OpenMeshTak Voice Comms"|' "$INI_FILE"
sudo sed -i 's|^;*users=.*|users=50|' "$INI_FILE"
sudo systemctl enable --now mumble-server
sudo murmurd -ini "$INI_FILE" -supw "$SUPERUSER_PASS" >/dev/null 2>&1 || true
if [ -f "$OMT_DIR/certs/server.crt" ] && [ -f "$OMT_DIR/certs/server.key" ]; then
    sudo cp "$OMT_DIR/certs/server.crt" /opt/omt-mumble-sync/server.crt
    sudo cp "$OMT_DIR/certs/server.key" /opt/omt-mumble-sync/server.key
    sudo chown -R mumble-server:mumble-server /opt/omt-mumble-sync/server.* 2>/dev/null || true
    sudo chmod 600 /opt/omt-mumble-sync/server.key
    sudo sed -i "s|^;*sslCert=.*|sslCert=/opt/omt-mumble-sync/server.crt|" "$INI_FILE"
    sudo sed -i "s|^;*sslKey=.*|sslKey=/opt/omt-mumble-sync/server.key|" "$INI_FILE"
fi
sudo systemctl restart mumble-server
sleep 2

# 6. Extract & compile Murmur.ice
echo "[+] Extracting and compiling Murmur Ice schema..."
sudo mkdir -p /opt/omt-mumble-sync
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
cd /opt/omt-mumble-sync
sudo slice2py -I"$(python3 -c 'import Ice; print(Ice.getSliceDir())')" /opt/omt-mumble-sync/Murmur.ice

# 7. Write initial config.json (starts paused until first API key is created in Web UI)
sudo tee /opt/omt-mumble-sync/config.json > /dev/null << CFGEOF
{
  "omt_backend": "http://${OMT_IP}:8080",
  "token": "",
  "pause_sync": true,
  "ice": "${ICE_SECRET}",
  "host": "${PUBLIC_HOST}",
  "port": "64738"
}
CFGEOF


# 8. Write sync.py
sudo tee /opt/omt-mumble-sync/sync.py > /dev/null << 'PYEOF'
import os, re, json, time, hashlib, threading, subprocess, urllib.parse, urllib3, requests, Ice, Murmur_ice
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
import MumbleServer as Murmur

urllib3.disable_warnings()
CFG_PATH = "/opt/omt-mumble-sync/config.json"
CFG = json.load(open(CFG_PATH))
HEADERS = {"Authorization": f"Bearer {CFG.get('token', '')}"}
ROSTER = {}

def refresh_backend_ip():
    try:
        ip = subprocess.check_output(["docker", "inspect", "-f", "{{range .NetworkSettings.Networks}}{{.IPAddress}}{{end}}", "openmeshtak"], timeout=5).decode().strip()
        if ip and f"http://{ip}:8080" != CFG.get("omt_backend"):
            CFG["omt_backend"] = f"http://{ip}:8080"
            with open(CFG_PATH, "w") as cf: json.dump(CFG, cf, indent=2)
            print(f"[+] Updated openmeshtak container IP to {CFG['omt_backend']}")
    except Exception:
        pass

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
    try:
        r_ev = requests.get(f"{CFG['omt_backend']}/api/v1/events", headers=HEADERS, timeout=10)
    except requests.exceptions.RequestException:
        refresh_backend_ip()
        r_ev = requests.get(f"{CFG['omt_backend']}/api/v1/events", headers=HEADERS, timeout=10)
    if r_ev.status_code in (401, 429):
        CFG["pause_sync"] = True
        print(f"[!] API returned {r_ev.status_code}; pausing polling until a new API key is created in Web UI.")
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

JS = """(async()=>{if(window.__m)return;window.__m=1;const check=async()=>{let ks=[];const tk=Object.values(localStorage).find(v=>typeof v==='string'&&v.startsWith('eyJ'));const hd=tk?{'Authorization':'Bearer '+tk}:{};for(const u of['/api/v1/principal','/api/v1/me/event-memberships']){try{const r=await fetch(u,{credentials:'include',headers:hd});if(r.ok){const d=await r.json();for(const i of(Array.isArray(d)?d:(d.items||[d]))){for(const k of[i?.userId,i?.id,i?.username,i?.callsign,i?.callsignOverride])if(k)ks.push(k)}}}catch(e){}}if(!ks.length)return;const r=await fetch('/mumble/api/link?_='+Date.now()+'&keys='+encodeURIComponent(ks.join(',')));const info=await r.json();if(!info.uri)return;let b=document.getElementById('omt-mb');if(!b){b=document.createElement('div');b.id='omt-mb';b.style.cssText='position:fixed;bottom:calc(16px + env(safe-area-inset-bottom));left:12px;right:12px;max-width:420px;margin:0 auto;z-index:2147483647;background:#0f172a;border:2px solid #22c55e;padding:10px 14px;border-radius:12px;box-shadow:0 8px 24px rgba(0,0,0,.6);display:flex;justify-content:space-between;align-items:center;gap:10px;font-family:system-ui,sans-serif;color:#fff';document.body.appendChild(b)}if(b.dataset.min==='1'){b.style.left='auto';b.style.width='auto';b.innerHTML='<button onclick="const p=this.parentElement;p.dataset.min=0;p.style.left=String.fromCharCode(49,50,112,120);p.style.width=String();window.__mchk()" style="background:#16a34a;color:#fff;border:none;padding:8px 12px;border-radius:8px;font-weight:700;cursor:pointer">Voice</button>';return}b.innerHTML='<div><div style="font-size:11px;color:#94a3b8">'+info.display+'</div><b>'+info.group+'</b></div><div style="display:flex;align-items:center;gap:8px"><a href="'+info.uri+'" style="background:#16a34a;color:#fff;text-decoration:none;padding:9px 14px;border-radius:8px;font-weight:700;white-space:nowrap">Join Voice</a><button onclick="this.parentElement.parentElement.dataset.min=1;window.__mchk()" style="background:#1e293b;color:#94a3b8;border:1px solid #334155;border-radius:8px;padding:7px 10px;font-weight:700;cursor:pointer">X</button></div>'};window.__mchk=check;check();setInterval(check,5000)})();"""

PYEOF

sudo tee -a /opt/omt-mumble-sync/sync.py > /dev/null << 'PYEOF2'

class Proxy(BaseHTTPRequestHandler):
    def log_message(self, *a): pass
    def forward(self):
        p = urllib.parse.urlparse(self.path)
        if p.path in ("/sw.js", "/registerSW.js"):
            kill_js = (
                "if('serviceWorker' in navigator){navigator.serviceWorker.getRegistrations().then(rs=>rs.forEach(r=>r.unregister()));}"
                "if(typeof self!=='undefined'&&self.registration){self.addEventListener('install',()=>self.skipWaiting());"
                "self.addEventListener('activate',e=>e.waitUntil(caches.keys().then(ks=>Promise.all(ks.map(k=>caches.delete(k)))).then(()=>self.registration.unregister()).then(()=>self.clients.matchAll()).then(cs=>cs.forEach(c=>c.navigate(c.url)))));}"
            ).encode()
            self.send_response(200); self.send_header("Content-Type", "application/javascript"); self.send_header("Cache-Control", "no-store"); self.send_header("Content-Length", str(len(kill_js))); self.end_headers(); self.wfile.write(kill_js); return
        if p.path == "/mumble/api/link":
            ks = urllib.parse.parse_qs(p.query).get("keys", [""])[0].split(",")
            e = next((ROSTER[k.strip().lower()] for k in ks if k.strip().lower() in ROSTER), None)
            out = {"display": e["display"], "group": e["group"], "uri": make_uri(e)} if e else {}
            self.send_response(200); self.send_header("Content-Type", "application/json"); self.send_header("Cache-Control", "no-store"); self.end_headers()
            self.wfile.write(json.dumps(out).encode()); return
        length = int(self.headers.get("Content-Length", 0))
        body = self.rfile.read(length) if length else None
        hdrs = {k: v for k, v in self.headers.items() if k.lower() not in ("host", "accept-encoding", "content-length", "if-none-match", "if-modified-since")}
        try:
            resp = requests.request(self.command, f"{CFG['omt_backend']}{self.path}", headers=hdrs, data=body, allow_redirects=False, timeout=30)
        except requests.exceptions.RequestException:
            refresh_backend_ip()
            resp = requests.request(self.command, f"{CFG['omt_backend']}{self.path}", headers=hdrs, data=body, allow_redirects=False, timeout=30)
        if self.command in ("POST", "PUT") and "omtk_ak_" in resp.text:
            try:
                toks = [t for t in re.findall(r"omtk_ak_[A-Za-z0-9_.-]+", resp.text) if len(t) > 40]
                if toks:
                    CFG["token"] = toks[0]
                    CFG.pop("pause_sync", None)
                    HEADERS["Authorization"] = f"Bearer {CFG['token']}"
                    with open(CFG_PATH, "w") as cf: json.dump(CFG, cf, indent=2)
                    print("[+] Auto-synced new API key from OpenMeshTak Web UI!")
            except Exception as e:
                print("[!] API key sync notice:", e)
        if not CFG.get("token") and self.command in ("POST", "GET") and resp.ok and ("/api/v1/auth" in p.path or "/api/v1/principal" in p.path):
            try:
                sess_hdrs = {k: v for k, v in hdrs.items() if k.lower() in ("cookie", "authorization")}
                for sc in resp.headers.get("Set-Cookie", "").split(","):
                    if "=" in sc:
                        kv = sc.split(";", 1)[0].strip()
                        sess_hdrs["Cookie"] = (sess_hdrs.get("Cookie", "") + "; " + kv).strip("; ")
                if sess_hdrs:
                    spec = requests.get(f"{CFG['omt_backend']}/api/openapi.json", timeout=5).json()
                    perms = [{"permission": pm, "eventId": None} for pm in spec.get("components", {}).get("schemas", {}).get("Permission", {}).get("enum", [])]
                    r_c = requests.post(f"{CFG['omt_backend']}/api/v1/api-clients", headers={**sess_hdrs, "Content-Type": "application/json"}, json={"name": "Mumble Auto-Sync", "description": "Auto-created by Mumble sidecar", "permissions": perms}, timeout=10)
                    if r_c.ok:
                        cid = r_c.json().get("id")
                        r_k = requests.post(f"{CFG['omt_backend']}/api/v1/api-clients/{cid}/api-keys", headers={**sess_hdrs, "Content-Type": "application/json"}, json={"name": "Mumble Auto-Sync Key"}, timeout=10)
                        if r_k.ok and r_k.json().get("key"):
                            CFG["token"] = r_k.json()["key"]
                            CFG.pop("pause_sync", None)
                            HEADERS["Authorization"] = f"Bearer {CFG['token']}"
                            with open(CFG_PATH, "w") as cf: json.dump(CFG, cf, indent=2)
                            print("[+] Auto-created Mumble API client & key on first Web UI login!")
            except Exception as e:
                print("[!] Auto-key provision notice:", e)
        if p.path == "/api/v1/tak-server/settings" and resp.ok:
            try:
                def find_host(obj):
                    if isinstance(obj, dict):
                        for k, v in obj.items():
                            if any(w in k.lower() for w in ("host", "domain", "address", "fqdn", "url")) and isinstance(v, str) and v.strip():
                                return v.strip()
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
            except Exception as e:
                print("[!] Settings parse notice:", e)
        content = resp.content
        is_html = "text/html" in resp.headers.get("Content-Type", "")
        body_close = b"\x3c/body\x3e"
        if is_html and body_close in content:
            inject = f"\x3cscript\x3e{JS}\x3c/script\x3e\x3c/body\x3e".encode()
            content = content.replace(body_close, inject, 1)
        self.send_response(resp.status_code)
        for k, v in resp.headers.items():
            if k.lower() not in ("content-encoding", "transfer-encoding", "content-length", "connection", "content-security-policy", "cache-control", "etag", "last-modified"):
                self.send_header(k, v)
        if is_html: self.send_header("Cache-Control", "no-store")
        self.send_header("Content-Length", str(len(content)))
        self.end_headers()
        self.wfile.write(content)
    do_GET = do_POST = do_PUT = do_PATCH = do_DELETE = forward

refresh_backend_ip()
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
PYEOF2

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
    sudo ufw allow 8443/tcp
    sudo ufw allow 64738/tcp
    sudo ufw allow 64738/udp
fi

# 11. Route Caddy through zero-typing portal proxy
[ -f "$OMT_DIR/Caddyfile" ] && cp "$OMT_DIR/Caddyfile" "$OMT_DIR/Caddyfile.bak"
DOCKER_GW=$(sudo docker inspect -f '{{range .NetworkSettings.Networks}}{{.Gateway}}{{end}}' openmeshtak 2>/dev/null || echo "172.18.0.1")
if [ -f "$OMT_DIR/Caddyfile" ] && grep -q "reverse_proxy " "$OMT_DIR/Caddyfile"; then
    sed -i "s|reverse_proxy .*|reverse_proxy ${DOCKER_GW}:6503|" "$OMT_DIR/Caddyfile"
else
    cat << CADDYEOF > "$OMT_DIR/Caddyfile"
:8443 {
    tls /certs/server.crt /certs/server.key
    reverse_proxy ${DOCKER_GW}:6503
}
CADDYEOF
fi
cd "$OMT_DIR" && sudo docker compose restart caddy

# 10b. Attempt automatic GCP VPC Firewall & Static IP setup
FW_STATUS="MANUAL_REQUIRED"
IP_STATUS="MANUAL_REQUIRED"
if command -v gcloud >/dev/null 2>&1; then
    if gcloud compute firewall-rules describe allow-openmeshtak-mumble >/dev/null 2>&1 || \
       gcloud compute firewall-rules create allow-openmeshtak-mumble --allow=tcp:8443,tcp:80,tcp:443,tcp:64738,udp:64738 --direction=INGRESS --quiet >/dev/null 2>&1; then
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
echo "Web Portal: https://${PUBLIC_HOST}:8443"
echo "Mumble SuperUser Password: ${SUPERUSER_PASS}"
if [ "$FW_STATUS" = "AUTO_OPENED" ]; then
    echo "GCP VPC Firewall: Ports TCP 8443 & TCP/UDP 64738 are OPEN."
else
    echo "IMPORTANT: Open TCP 8443 and TCP/UDP 64738 in your GCP VPC Firewall:"
    echo "  gcloud compute firewall-rules create allow-openmeshtak-mumble --allow=tcp:8443,tcp:80,tcp:443,tcp:64738,udp:64738 --direction=INGRESS"
fi
if [ "$IP_STATUS" = "STATIC_RESERVED" ]; then
    echo "GCP Static IP: ${PUBLIC_HOST} is reserved as a static IP."
else
    echo "TIP: Promote ${PUBLIC_HOST} to a static IP in GCP VPC -> IP addresses (free while VM is running)."
fi
echo "OMT Setup Bootstrap Token: $(sudo docker compose -f \"$OMT_DIR/docker-compose.yml\" logs core 2>/dev/null | grep -oE \"[A-Za-z0-9_-]{24,}\" | tail -n 1)"
echo "Next: Log into the Web UI and create an Admin API Key to start voice sync."
echo "============================================================"
