import struct, os, sys
from capstone import Cs, CS_ARCH_X86, CS_MODE_64

_HERE = os.path.dirname(os.path.abspath(__file__))

# 用法：patch_linux.py [已脱壳的原始二进制] [输出文件]
SRC = sys.argv[1] if len(sys.argv) > 1 else os.path.join(_HERE, "mmwx.unpacked")
OUTDIR = os.path.join(_HERE, "out")
OUT = sys.argv[2] if len(sys.argv) > 2 else os.path.join(OUTDIR, "mmwx-linux-amd64-unpacked")
TEXT_OFF_BIAS = 0x1000          # 文件偏移 = entry + 0x1000（__text 起始）

STUB_TRUE  = b'\xb8\x01\x00\x00\x00\xc3'                    # mov eax,1 ; ret
STUB_FALSE = b'\x31\xc0\xc3'                                  # xor eax,eax ; ret
STUB_LEVEL = b'\xb8\x02\x00\x00\x00\xc3'                    # mov eax,2 ; ret
STUB_QUOTA = b'\x48\xb8\x40\x42\x0f\x00\x00\x00\x00\x00\xc3'  # mov rax,1000000 ; ret

BACKEND = [
    ("WFLaYd.(*XOT34ExSvGR).HasFeature",             0x1be4d80, STUB_TRUE),
    ("WFLaYd.(*XOT34ExSvGR).HasFeatureForDataPlane", 0x1be5000, STUB_TRUE),
    ("WFLaYd.(*XOT34ExSvGR).IsValid",                0x1be3ec0, STUB_TRUE),
    ("WFLaYd.(*XOT34ExSvGR).CanUsePremiumTheme",     0x1be3f80, STUB_TRUE),
    ("WFLaYd.(*XOT34ExSvGR).QuotaEnforced",          0x1be40c0, STUB_FALSE),
    ("WFLaYd.(*XOT34ExSvGR).AgentGuardRequired",     0x1be4b60, STUB_FALSE),
    ("WFLaYd.(*XOT34ExSvGR).VerificationLevel",      0x1be4940, STUB_LEVEL),
    ("WFLaYd.(*XOT34ExSvGR).EffectiveServerQuota",   0x1be4180, STUB_QUOTA),
    ("WFLaYd.(*XOT34ExSvGR).EffectiveNodeQuota",     0x1be45c0, STUB_QUOTA),
    ("WFLaYd.(*XOT34ExSvGR).EffectiveUserQuota",     0x1be4780, STUB_QUOTA),
]

data = bytearray(open(SRC, 'rb').read())
orig = bytes(data)

md = Cs(CS_ARCH_X86, CS_MODE_64)
for label, entry, blob in BACKEND:
    off = entry + TEXT_OFF_BIAS
    pro = orig[off:off+8]
    if not (pro.startswith(b'\x49\x3b\x66') or pro.startswith(b'\x4c\x8d\x64\x24')
            or pro.startswith(b'\x4c\x8d\xa4\x24')
            or pro.startswith(b'\x48\x83\xec') or pro.startswith(b'\x65\x48\x8b\x0c\x25')
            or pro.startswith(b'\x4c\x8b\x54\x24')):
        raise SystemExit("entry does not look like Go prologue: %s %s" % (label, pro.hex()))
    data[off:off+len(blob)] = blob
    ins = " ; ".join("%s %s" % (i.mnemonic, i.op_str) for i in md.disasm(bytes(blob), entry))
    print("patch %-48s off=0x%08x  %s" % (label, off, ins))

# ---------------- frontend JS ----------------
A1 = ("return{'verified':!0x1,'features':[],'quota':zg,'unverifiedClaim':!!_0x163f37?.['valid']"
      "&&!!_0x372a9e?.['name']&&_0x372a9e['name']!=='TRIAL'&&_0x48257a,'failure':_0x468e99};")
N1 = ("return{'verified':!0x0,'features':['premium_theme'],'quota':{'servers':0x2710,'nodes':0x2710,"
      "'users':0x2710},'unverifiedClaim':!0x1,'failure':null")

A2 = "return _0xb30743&&_0xb30743['_verified']?_0xb30743['_verified']['features']['includes']('premium_theme'):!0x1;"
N2 = "return !0x0"

A3 = "Un(_0x28bcc4,Hn)['features']['includes'](_0xf882c3)"
N3 = "!0x0"

def comment_pad(head, total, tail=""):
    need = total - len(head) - len(tail) - 4
    if need < 0:
        raise SystemExit("replacement too long: %r" % head[:50])
    s = head + "/*" + "=" * need + "*/" + tail
    assert len(s) == total
    return s

pairs = []
pad1 = len(A1) - len(N1) - 2
if pad1 < 0: raise SystemExit("A1 head too long")
pairs.append((A1, N1 + " " * pad1 + "};"))
pairs.append((A2, comment_pad(N2, len(A2))))
pairs.append((A3, comment_pad(N3, len(A3))))

for a, b in pairs:
    ab, bb = a.encode(), b.encode()
    assert len(ab) == len(bb)
    idx, n = -1, 0
    while True:
        idx = orig.find(ab, idx + 1)
        if idx < 0: break
        data[idx:idx+len(ab)] = bb
        n += 1
        print("js patch len=%d at 0x%x : %s" % (len(ab), idx, a[:56]))
    if n != 1:
        raise SystemExit("expected exactly 1 occurrence, got %d for %r" % (n, a[:40]))

OS_START = "function OS("
OS_END = "const zg={'servers':0x1,'nodes':0x5,'users':0x3}"
OS_CODE = ("function OS(){const _0x1c0de9={'features':['premium_theme'],'max_servers':0x2710,"
           "'max_nodes':0x2710,'max_users':0x2710,'plan_name':'PRO','plan_display_name':'PRO',"
           "'paid':!0x0,'license_expires_at':'2099-12-31T00:00:00Z'};"
           "return{'ok':!0x0,'verified':{'claims':_0x1c0de9,'hasFeature':_0x2e7b75=>"
           "_0x1c0de9['features']['includes'](_0x2e7b75)??!0x1}};}")
os_i = orig.find(OS_START.encode()); os_j = orig.find(OS_END.encode())
if os_i < 0 or os_j < 0 or os_j <= os_i: raise SystemExit("OS region not found")
region = orig[os_i:os_j]
assert region.count(b"function ") == 1 and b"*/" not in region
data[os_i:os_j] = (OS_CODE + "/*" + "=" * (len(region) - len(OS_CODE) - 4) + "*/").encode()
assert len(data[os_i:os_j]) == len(region)
print("js patch OS verifier: region=%d at 0x%x" % (len(region), os_i))

NK_START = "function nk("; NK_END = "}function ok("
NK_CODE = ("function nk(_0xc13daf='user',_0x4d3a80=!0x0,_0x5d427a){"
           "return{'valid':!0x0,'name':'','displayName':'','nameMode':'both','planName':''};}")
nk_i = orig.find(NK_START.encode()); nk_j = orig.find(NK_END.encode())
if nk_i < 0 or nk_j < 0 or nk_j <= nk_i: raise SystemExit("nk region not found")
nk_region = orig[nk_i:nk_j + 1]
assert nk_region.count(b"function ") == 1 and b"*/" not in nk_region
data[nk_i:nk_j + 1] = (NK_CODE + "/*" + "=" * (len(nk_region) - len(NK_CODE) - 4) + "*/").encode()
assert len(data[nk_i:nk_j + 1]) == len(nk_region)
print("js patch nk badge: region=%d at 0x%x" % (len(nk_region), nk_i))

TAB = "{'value':'license','labelKey':'tabs.license'}"
tab_i = orig.find(TAB.encode())
if tab_i < 0 or orig.count(TAB.encode()) != 1: raise SystemExit("license tab anchor not unique")
data[tab_i:tab_i + len(TAB)] = ("...[]" + " " * (len(TAB) - 5)).encode()
print("js patch remove license tab at 0x%x" % tab_i)

os.makedirs(os.path.dirname(os.path.abspath(OUT)), exist_ok=True)
open(OUT, 'wb').write(bytes(data))
os.chmod(OUT, 0o755)
print("written", OUT, len(data), "bytes; equal size:", len(data) == len(orig))
