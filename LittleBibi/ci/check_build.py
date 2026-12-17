#!/usr/bin/env python3
"""LittleBibi için elle imzalama hazırlığı.

Apple'ın API anahtarı iCloud kapsayıcılarını göremediği için (401) Xcode'un otomatik
bulut imzası iCloud yetkili uygulamada çalışmıyor. Bu betik aynı API anahtarıyla:
  1. bir dağıtım sertifikası bulur ya da (yılda bir kez) oluşturur,
  2. uygulama ve widget için App Store profillerini yeniler,
  3. anahtar, sertifika ve profilleri imzalama adımının kullanacağı yerlere yazar.

Sertifikanın özel anahtarı hiçbir yerde saklanmaz; her çalıştırmada mevcut API
anahtarından aynı şekilde türetilir; sertifika yılda bir kez yenilenir. Yalnızca Python standart kitaplığı ve openssl kullanır.
"""
import base64, hashlib, json, os, subprocess, sys, time, urllib.error, urllib.parse, urllib.request

KEY_ID = os.environ["ASC_KEY_ID"]
ISSUER = os.environ["ASC_ISSUER_ID"]
P8 = sys.argv[1]
TARGETS = [("com.cengiz.bebek", "LittleBibi CI App"), ("com.cengiz.bebek.widget", "LittleBibi CI Widget")]
API = "https://api.appstoreconnect.apple.com"


def b64u(b):
    return base64.urlsafe_b64encode(b).rstrip(b"=").decode()


# ---- Belirlenimli RSA anahtarı ----
class Stream:
    def __init__(self, seed):
        self.seed, self.n = seed, 0

    def take(self, nbytes):
        out = b""
        while len(out) < nbytes:
            out += hashlib.sha256(self.seed + self.n.to_bytes(8, "big")).digest()
            self.n += 1
        return out[:nbytes]


SMALL = [p for p in range(3, 2000, 2) if all(p % q for q in range(3, int(p ** 0.5) + 1, 2))]


def is_prime(n, stream):
    for p in SMALL:
        if n % p == 0:
            return n == p
    d, r = n - 1, 0
    while d % 2 == 0:
        d //= 2
        r += 1
    for _ in range(40):
        a = 2 + int.from_bytes(stream.take(64), "big") % (n - 4)
        x = pow(a, d, n)
        if x in (1, n - 1):
            continue
        for _ in range(r - 1):
            x = pow(x, 2, n)
            if x == n - 1:
                break
        else:
            return False
    return True


def gen_prime(stream, bits=1024):
    while True:
        c = int.from_bytes(stream.take(bits // 8), "big")
        c |= (3 << (bits - 2)) | 1
        if (c - 1) % 65537 and is_prime(c, stream):
            return c


def der_int(v):
    b = v.to_bytes((v.bit_length() + 8) // 8 or 1, "big")
    return b"\x02" + der_len(len(b)) + b


def der_len(n):
    if n < 128:
        return bytes([n])
    b = n.to_bytes((n.bit_length() + 7) // 8, "big")
    return bytes([0x80 | len(b)]) + b


def rsa_pem(seed):
    s = Stream(seed)
    p, q = gen_prime(s), gen_prime(s)
    if p < q:
        p, q = q, p
    n, e = p * q, 65537
    d = pow(e, -1, (p - 1) * (q - 1))
    body = b"".join(der_int(v) for v in (0, n, e, d, p, q, d % (p - 1), d % (q - 1), pow(q, -1, p)))
    der = b"\x30" + der_len(len(body)) + body
    b64 = base64.encodebytes(der).decode()
    return "-----BEGIN RSA PRIVATE KEY-----\n" + b64 + "-----END RSA PRIVATE KEY-----\n", n


# ---- App Store Connect API ----
def token():
    head = b64u(json.dumps({"alg": "ES256", "kid": KEY_ID, "typ": "JWT"}).encode())
    now = int(time.time())
    body = b64u(json.dumps({"iss": ISSUER, "iat": now, "exp": now + 900, "aud": "appstoreconnect-v1"}).encode())
    msg = (head + "." + body).encode()
    sig = subprocess.run(["openssl", "dgst", "-sha256", "-sign", P8], input=msg, capture_output=True, check=True).stdout
    # DER (SEQUENCE{INTEGER r, INTEGER s}) -> r||s
    i = 2 if sig[1] < 128 else 2 + (sig[1] & 0x7F)
    rl = sig[i + 1]
    r = int.from_bytes(sig[i + 2:i + 2 + rl], "big")
    j = i + 2 + rl
    sl = sig[j + 1]
    s = int.from_bytes(sig[j + 2:j + 2 + sl], "big")
    return head + "." + body + "." + b64u(r.to_bytes(32, "big") + s.to_bytes(32, "big"))


TOKEN = None


def api(method, path, payload=None):
    global TOKEN
    TOKEN = TOKEN or token()
    req = urllib.request.Request(API + path, method=method, data=json.dumps(payload).encode() if payload else None)
    req.add_header("Authorization", "Bearer " + TOKEN)
    req.add_header("Content-Type", "application/json")
    try:
        with urllib.request.urlopen(req, timeout=60) as resp:
            raw = resp.read()
            return json.loads(raw) if raw else {}
    except urllib.error.HTTPError as e:
        detail = e.read().decode(errors="replace")[:1500]
        sys.exit(f"API hatası {method} {path.split('?')[0]}: {e.code}\n{detail}")


def q(params):
    return "?" + urllib.parse.urlencode(params)



app = api("GET", "/v1/apps" + q({"filter[bundleId]": "com.cengiz.bebek"}))["data"][0]
builds = api("GET", "/v1/builds" + q({"filter[app]": app["id"], "sort": "-uploadedDate", "limit": 4}))["data"]
for b in builds:
    a = b["attributes"]
    print(a["version"], a["processingState"], a.get("uploadedDate"), "expired" if a.get("expired") else "")

# TestFlight durumu ve gruplar
groups = api("GET", "/v1/apps/" + app["id"] + "/betaGroups")["data"]
for g in groups:
    ga = g["attributes"]
    gb = api("GET", "/v1/betaGroups/" + g["id"] + "/builds" + q({"limit": 5}))["data"]
    print("Grup:", ga["name"], "| iç:", ga.get("isInternalGroup"), "| otomatik:", ga.get("hasAccessToAllBuilds"),
          "| derlemeler:", [x["attributes"]["version"] for x in gb])
for b in builds[:2]:
    d = api("GET", "/v1/builds/" + b["id"] + "/buildBetaDetail")["data"]["attributes"]
    print("Derleme", b["attributes"]["version"], "iç durum:", d.get("internalBuildState"), "| dış:", d.get("externalBuildState"),
          "| uyumluluk:", b["attributes"].get("usesNonExemptEncryption"))
if os.environ.get("LB_FIX"):
    new = builds[0]
    for g in groups:
        if g["attributes"].get("isInternalGroup"):
            gb = api("GET", "/v1/betaGroups/" + g["id"] + "/builds" + q({"limit": 5}))["data"]
            if not any(x["id"] == new["id"] for x in gb):
                api("POST", "/v1/betaGroups/" + g["id"] + "/relationships/builds", {"data": [{"type": "builds", "id": new["id"]}]})
                print("Derleme gruba eklendi:", g["attributes"]["name"])
