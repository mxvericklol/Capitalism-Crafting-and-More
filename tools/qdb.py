"""Read QuestieDB's baked TOC metadata (base64 CBOR rows) offline. Usage: import qdb; db = qdb.Load(tocPath)"""
import base64, struct, re


def cbor(b, i=0):
    ib = b[i]; mt, ai = ib >> 5, ib & 31; i += 1
    if ai < 24: val = ai
    elif ai == 24: val = b[i]; i += 1
    elif ai == 25:
        if mt == 7: return struct.unpack(">e", b[i:i+2])[0], i + 2       # a half-precision float
        val = struct.unpack(">H", b[i:i+2])[0]; i += 2
    elif ai == 26:
        if mt == 7: return struct.unpack(">f", b[i:i+4])[0], i + 4
        val = struct.unpack(">I", b[i:i+4])[0]; i += 4
    elif ai == 27:
        if mt == 7: return struct.unpack(">d", b[i:i+8])[0], i + 8
        val = struct.unpack(">Q", b[i:i+8])[0]; i += 8
    else: raise ValueError("indefinite cbor %d" % ai)
    if mt == 0: return val, i
    if mt == 1: return -1 - val, i
    if mt == 2: return b[i:i+val], i + val
    if mt == 3: return b[i:i+val].decode("utf-8", "replace"), i + val
    if mt == 4:
        out = []
        for _ in range(val):
            v, i = cbor(b, i); out.append(v)
        return out, i
    if mt == 5:
        out = {}
        for _ in range(val):
            k, i = cbor(b, i); v, i = cbor(b, i); out[k] = v
        return out, i
    if mt == 6: return cbor(b, i)
    if mt == 7:
        if val == 20: return False, i
        if val == 21: return True, i
        return None, i
    raise ValueError(mt)


class DB:
    def __init__(self, path):
        self.kv = {}
        rx = re.compile(r"^## (X-[^:]+):\s?(.*)$")
        with open(path, encoding="utf-8", errors="replace") as f:
            for line in f:
                m = rx.match(line.rstrip("\r\n"))
                if m: self.kv[m.group(1)] = m.group(2)

    def stored(self, key):
        v = self.kv.get(key)
        if v is None: return None
        if v.startswith("~"):
            n = int(re.match(r"~(\d+)", v).group(1))
            v = "".join(self.kv[key + "-" + str(k)] for k in range(1, n + 1))
        return v

    def dec(self, key):
        v = self.stored(key)
        if v is None: return None
        return cbor(base64.b64decode(v))[0]

    def row(self, kind, id):
        r = self.dec("X-%s-%d-S" % (kind, id))
        if r is None: return None
        if isinstance(r, list): r = {i + 1: x for i, x in enumerate(r)}
        return r

    def field(self, kind, id, idx, row=None):
        row = row if row is not None else self.row(kind, id)
        if row is None: return None
        if idx in row: return row[idx]
        p = row.get(b"p", row.get("p", 0))
        if (p >> (idx - 1)) & 1:
            return self.dec("X-%s-%d-%d" % (kind, id, idx))
        return None


def Load(path): return DB(path)
