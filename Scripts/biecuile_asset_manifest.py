#!/usr/bin/env python3
"""读写 BieCuiLe（Flutter）的 AssetManifest.bin（Dart StandardMessageCodec 格式）。

用法:
  python biecuile_asset_manifest.py <AssetManifest.bin> [dump|roundtrip]
作为模块导入后可用 load()/dump()/add_assets() 做改包时注册新资源。
"""
import json
import struct
import sys

# Dart StandardMessageCodec value type tags
V_NULL, V_TRUE, V_FALSE, V_INT32, V_INT64, V_BIGINT, V_FLOAT64, V_STRING, \
    V_UINT8LIST, V_INT32LIST, V_INT64LIST, V_FLOAT64LIST, V_LIST, V_MAP, V_FLOAT32LIST = range(15)


class Reader:
    def __init__(self, data: bytes):
        self.b = data
        self.i = 0

    def u8(self) -> int:
        v = self.b[self.i]
        self.i += 1
        return v

    def size(self) -> int:
        v = self.u8()
        if v < 254:
            return v
        if v == 254:
            v = struct.unpack_from("<H", self.b, self.i)[0]
            self.i += 2
            return v
        v = struct.unpack_from("<I", self.b, self.i)[0]
        self.i += 4
        return v

    def value(self):
        t = self.u8()
        if t == V_NULL:
            return None
        if t == V_TRUE:
            return True
        if t == V_FALSE:
            return False
        if t == V_INT32:
            v = struct.unpack_from("<i", self.b, self.i)[0]
            self.i += 4
            return v
        if t == V_INT64:
            v = struct.unpack_from("<q", self.b, self.i)[0]
            self.i += 8
            return v
        if t == V_FLOAT64:
            v = struct.unpack_from("<d", self.b, self.i)[0]
            self.i += 8
            return v
        if t == V_STRING:
            n = self.size()
            s = self.b[self.i:self.i + n]
            self.i += n
            return s.decode("utf-8")
        if t == V_UINT8LIST:
            n = self.size()
            s = bytes(self.b[self.i:self.i + n])
            self.i += n
            return ("uint8list", s)
        if t == V_INT32LIST:
            n = self.size()
            self.i += 4 * n
            return ("int32list", n)
        if t == V_INT64LIST:
            n = self.size()
            self.i += 8 * n
            return ("int64list", n)
        if t == V_FLOAT64LIST:
            n = self.size()
            self.i += 8 * n
            return ("float64list", n)
        if t == V_FLOAT32LIST:
            n = self.size()
            self.i += 4 * n
            return ("float32list", n)
        if t == V_LIST:
            n = self.size()
            return [self.value() for _ in range(n)]
        if t == V_MAP:
            n = self.size()
            out = {}
            for _ in range(n):
                k = self.value()
                v = self.value()
                out[k if not isinstance(k, (list, dict)) else json.dumps(k, default=str)] = v
            return out
        raise ValueError("unknown StandardMessageCodec type %d at offset %d" % (t, self.i - 1))


class Writer:
    def __init__(self):
        self.b = bytearray()

    def size(self, n: int):
        if n < 254:
            self.b.append(n)
        elif n <= 0xFFFF:
            self.b.append(254)
            self.b += struct.pack("<H", n)
        else:
            self.b.append(255)
            self.b += struct.pack("<I", n)

    def value(self, v):
        if v is None:
            self.b.append(V_NULL)
        elif v is True:
            self.b.append(V_TRUE)
        elif v is False:
            self.b.append(V_FALSE)
        elif isinstance(v, int):
            if -0x80000000 <= v <= 0x7FFFFFFF:
                self.b.append(V_INT32)
                self.b += struct.pack("<i", v)
            else:
                self.b.append(V_INT64)
                self.b += struct.pack("<q", v)
        elif isinstance(v, float):
            self.b.append(V_FLOAT64)
            self.b += struct.pack("<d", v)
        elif isinstance(v, str):
            raw = v.encode("utf-8")
            self.b.append(V_STRING)
            self.size(len(raw))
            self.b += raw
        elif isinstance(v, bytes):
            self.b.append(V_UINT8LIST)
            self.size(len(v))
            self.b += v
        elif isinstance(v, (list, tuple)):
            self.b.append(V_LIST)
            self.size(len(v))
            for item in v:
                self.value(item)
        elif isinstance(v, dict):
            self.b.append(V_MAP)
            self.size(len(v))
            for k, val in v.items():
                self.value(k)
                self.value(val)
        else:
            raise TypeError("unsupported type %r" % type(v))


def loads(data: bytes):
    r = Reader(data)
    v = r.value()
    if r.i != len(data):
        raise ValueError("trailing bytes: consumed %d of %d" % (r.i, len(data)))
    return v


def dumps(value) -> bytes:
    w = Writer()
    w.value(value)
    return bytes(w.b)


if __name__ == "__main__":
    if len(sys.argv) < 2:
        print(__doc__)
        sys.exit(2)
    path = sys.argv[1]
    data = open(path, "rb").read()
    manifest = loads(data)
    mode = sys.argv[2] if len(sys.argv) > 2 else "dump"
    print("root type:", type(manifest).__name__, "keys:", len(manifest))
    keys = list(manifest.keys()) if isinstance(manifest, dict) else []
    print("first keys:", keys[:3])
    print("badge keys:", [k for k in keys if "badge" in str(k)][:3], "total", sum(1 for k in keys if "badge" in str(k)))
    sample_key = next((k for k in keys if "badge" in str(k)), keys[0] if keys else None)
    if sample_key is not None:
        print("sample:", sample_key, "->", json.dumps(manifest[sample_key], ensure_ascii=False)[:400])
    if mode == "roundtrip":
        out = dumps(manifest)
        print("roundtrip identical:", out == data, "len", len(out), "vs", len(data))
        if out != data:
            for i in range(min(len(out), len(data))):
                if out[i] != data[i]:
                    print("first diff at", i, out[i], data[i])
                    break
