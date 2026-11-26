
import struct, sys, os

_HERE = os.path.dirname(os.path.abspath(__file__))

# 用法：patch_darwin.py [原始二进制] [输出文件]
SRC = sys.argv[1] if len(sys.argv) > 1 else os.path.join(_HERE, "mmwx-darwin-arm64")
OUT = sys.argv[2] if len(sys.argv) > 2 else os.path.join(_HERE, "out", "mmwx-darwin-arm64")
TEXT_VM_BASE = 0x100000000

def arm64_mov_ret_bool(val):
    # mov w0, #val ; ret
    return struct.pack('<I', 0x52800000 | ((val & 0xffff) << 5)) + b'\xc0\x03\x5f\xd6'

def arm64_mov_ret_imm64(val):
    # movz x0, #(val & 0xffff) ; movk x0, #(val>>16)&0xffff, lsl 16 ; ret
    parts = []
    v = val & 0xffffffffffffffff
    movz = 0xd2800000 | ((v & 0xffff) << 5)
    parts.append(struct.pack('<I', movz))
    hi = (v >> 16) & 0xffff
    if hi:
        movk = 0xf2800000 | (1 << 21) | (hi << 5)
        parts.append(struct.pack('<I', movk))
    parts.append(b'\xc0\x03\x5f\xd6')
    return b''.join(parts)

BACKEND = [
    ("WFLaYd.(*XOT34ExSvGR).HasFeature",            0x10178bc60, arm64_mov_ret_bool(1)),
    ("WFLaYd.(*XOT34ExSvGR).HasFeatureForDataPlane",0x10178be70, arm64_mov_ret_bool(1)),
    ("WFLaYd.(*XOT34ExSvGR).IsValid",               0x10178af20, arm64_mov_ret_bool(1)),
    ("WFLaYd.(*XOT34ExSvGR).CanUsePremiumTheme",    0x10178b010, arm64_mov_ret_bool(1)),
    ("WFLaYd.(*XOT34ExSvGR).QuotaEnforced",         0x10178b150, arm64_mov_ret_bool(0)),
    ("WFLaYd.(*XOT34ExSvGR).AgentGuardRequired",    0x10178baa0, arm64_mov_ret_bool(0)),
    ("WFLaYd.(*XOT34ExSvGR).VerificationLevel",     0x10178b8f0, arm64_mov_ret_bool(2)),
    ("WFLaYd.(*XOT34ExSvGR).EffectiveServerQuota",  0x10178b240, arm64_mov_ret_imm64(1000000)),
    ("WFLaYd.(*XOT34ExSvGR).EffectiveNodeQuota",    0x10178b5f0, arm64_mov_ret_imm64(1000000)),
    ("WFLaYd.(*XOT34ExSvGR).EffectiveUserQuota",    0x10178b770, arm64_mov_ret_imm64(1000000)),
]

data = bytearray(open(SRC,'rb').read())
orig = bytes(data)

def patch_bytes(vm, blob, label):
    off = vm - TEXT_VM_BASE
    before = bytes(data[off:off+16])
    data[off:off+len(blob)] = blob
    print("patch %-46s off=0x%08x  %s -> %s" % (label, off, before[:len(blob)].hex(), blob.hex()))

for label, vm, blob in BACKEND:
    patch_bytes(vm, blob, label)

# ---------- frontend JS ----------
A1 = "return{'verified':!0x1,'features':[],'quota':Xg,'unverifiedClaim':!!_0x50078d?.['valid']&&!!_0x210ad3?.['name']&&_0x210ad3['name']!=='TRIAL'&&_0x8bca4e,'failure':_0x2f7b8f};"
N1 = "return{'verified':!0x0,'features':['premium_theme'],'quota':{'servers':0x2710,'nodes':0x2710,'users':0x2710},'unverifiedClaim':!0x1,'failure':null"

A2 = "return _0x28a647&&_0x28a647['_verified']?_0x28a647['_verified']['features']['includes']('premium_theme'):!0x1;"
N2 = "return !0x0"

A3 = "Un(_0x357ea6,Hn)['features']['includes'](_0x2f11c0)"
N3 = "!0x0"

def js_patch(orig_text, new_head, tail="", fill="/*", close="*/"):
    # pad with a comment so the replacement keeps the exact byte length
    if tail:
        raise SystemExit("tail not supported")
    body_len = len(orig_text)
    head = new_head
    need = body_len - len(head) - 4  # 4 = '/*' + '*/'
    if need < 0:
        raise SystemExit("replacement too long for %r" % orig_text[:40])
    pad = head + "/*" + "="*need + "*/"
    assert len(pad) == body_len, (len(pad), body_len)
    return pad

js_pairs = []
# A1 needs its own structure: pad inside the object, before closing brace
head1 = N1
pad_len = len(A1) - len(head1) - 2   # '};' is two characters
if pad_len < 0: raise SystemExit("A1 too long")
js_pairs.append((A1, head1 + " "*pad_len + "};"))
js_pairs.append((A2, js_patch(A2, N2)))
js_pairs.append((A3, js_patch(A3, N3)))

# 整个验证函数 OS 替换为恒定成功返回（区域足够长，容纳伪造 claims）
OS_START = "function OS("
OS_END = "const Xg={'servers':0x1,'nodes':0x5,'users':0x3}"
OS_CODE = ("function OS(){const _0x1c0de9={'features':['premium_theme'],'max_servers':0x2710,"
           "'max_nodes':0x2710,'max_users':0x2710,'plan_name':'PRO','plan_display_name':'PRO',"
           "'paid':!0x0,'license_expires_at':'2099-12-31T00:00:00Z'};"
           "return{'ok':!0x0,'verified':{'claims':_0x1c0de9,'hasFeature':_0x2e7b75=>"
           "_0x1c0de9['features']['includes'](_0x2e7b75)??!0x1}};}")

os_i = orig.find(OS_START.encode())
os_j = orig.find(OS_END.encode())
if os_i < 0 or os_j < 0 or os_j <= os_i:
    raise SystemExit("OS region not found")
region = orig[os_i:os_j]
assert region.count(b"function ") == 1, region[:120]
assert b"*/" not in region
need = len(region) - len(OS_CODE) - 4
assert need >= 0, (len(region), len(OS_CODE))
os_new = (OS_CODE + "/*" + "=" * need + "*/").encode()
assert len(os_new) == len(region)
data[os_i:os_j] = os_new
print("js patch OS verifier: region len=%d at 0x%x" % (len(region), os_i))

# 称号徽章数据源 nk() 置空，所有位置（登录页/关于/探针）不再显示许可证称号
NK_START = "function nk("
NK_END = "}function ok("
NK_CODE = ("function nk(_0x2ffde7='user',_0x41f6e4=!0x0,_0x1bfd3c){"
           "return{'valid':!0x0,'name':'','displayName':'','nameMode':'both','planName':''};}")
nk_i = orig.find(NK_START.encode())
nk_j = orig.find(NK_END.encode())
if nk_i < 0 or nk_j < 0 or nk_j <= nk_i:
    raise SystemExit("nk region not found")
nk_region = orig[nk_i:nk_j + 1]
assert nk_region.count(b"function ") == 1, nk_region[:120]
assert b"*/" not in nk_region
nk_need = len(nk_region) - len(NK_CODE) - 4
assert nk_need >= 0, (len(nk_region), len(NK_CODE))
nk_new = (NK_CODE + "/*" + "=" * nk_need + "*/").encode()
assert len(nk_new) == len(nk_region)
data[nk_i:nk_j + 1] = nk_new
print("js patch nk badge: region len=%d at 0x%x" % (len(nk_region), nk_i))

# 系统设置里移除「许可证」标签（用空数组展开占位，保持长度）
TAB = "{'value':'license','labelKey':'tabs.license'}"
tab_i = orig.find(TAB.encode())
assert tab_i > 0
assert orig.count(TAB.encode()) == 1
tab_new = ("...[]" + " " * (len(TAB) - 5)).encode()
assert len(tab_new) == len(TAB)
data[tab_i:tab_i + len(TAB)] = tab_new
print("js patch remove license tab at 0x%x" % tab_i)

for a, b in js_pairs:
    assert len(a) == len(b), (len(a), len(b), a[:40])
    ab, bb = a.encode(), b.encode()
    assert len(ab) == len(bb), (len(ab), len(bb))
    n = orig.count(ab)
    if n != 1:
        raise SystemExit("expected exactly 1 occurrence, got %d for %r" % (n, a[:40]))
    print("js patch occurrences=%d len=%d : %s" % (n, len(ab), a[:60].replace("\n"," ")))
    idx = orig.find(ab)
    data[idx:idx+len(ab)] = bb
    print("   at file offset 0x%x" % idx)

os.makedirs(os.path.dirname(os.path.abspath(OUT)), exist_ok=True)
open(OUT,'wb').write(bytes(data))
os.chmod(OUT, 0o755)
print("written", OUT, len(data), "bytes; size equal:", len(data)==len(orig))
