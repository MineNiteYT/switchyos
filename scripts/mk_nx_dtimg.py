#!/usr/bin/env python3
"""Erzeugt ein NX dtimg (Switchroot/L4T/Android-dt_table-Format) für ODIN.

Format rückwärts abgeleitet aus Armada armada-switch-sd-files.zip
(switchroot/armada/nx-plat.dtimg, Release switch-2026.12.08).

Header (BE, 32 Byte, exakt wie Armada nx-plat.dtimg):
  magic(0xd7b7ab1e), total_size, page_size(0x20), dt_entry_size(0x20),
  dt_entry_count, dt_entries_offset(0x20), header_field6(1000 = 0x3e8), version(0)

Entry (BE, 32 Byte): size, offset, id(4 ASCII), rev(u32), custom[4](u32)
DTB-Payload muss am Offset mit FDT-Magic 0xd00dfeed beginnen.
"""
from __future__ import annotations

import os
import struct
import sys

MAGIC = 0xD7B7AB1E  # NX dtimg (BE)
FDT_MAGIC = 0xD00DFEED
HEADER_FMT = ">8I"
ENTRY_FMT = ">IIIIIIII"  # size, offset, id(u32), rev, custom0..3 (32 bytes)


def be_u32_from_ascii4(name: str) -> int:
    b = name.encode("ascii")
    if len(b) != 4:
        raise ValueError(f"id must be 4 ASCII chars: {name!r}")
    return struct.unpack(">I", b)[0]


def main() -> int:
    # usage: mk_nx_dtimg.py <out.dtimg> <ID:rev_hex:dtb_path> [...]
    # also supports legacy: mk_nx_dtimg.py <odin_dtb> <odin2_dtb_or_-> <out.dtimg>
    if len(sys.argv) == 4 and not sys.argv[1].endswith('.dtimg') and sys.argv[3].endswith('.dtimg'):
        odin_path, odin2_path, out_path = sys.argv[1], sys.argv[2], sys.argv[3]
        specs = [("ODIN", 0, odin_path)]
        if odin2_path != "-":
            specs.append(("ODIN", 0x0B01, odin2_path))
    elif len(sys.argv) >= 3 and sys.argv[1].endswith('.dtimg'):
        out_path = sys.argv[1]
        specs = []
        for arg in sys.argv[2:]:
            # ID:rev_hex:dtb_path
            ident, rev_s, path = arg.split(":", 2)
            specs.append((ident, int(rev_s, 0), path))
    else:
        print(
            "usage: mk_nx_dtimg.py <out.dtimg> <ID:rev_hex:dtb_path> [...]\n"
            "   or: mk_nx_dtimg.py <odin_dtb> <odin2_dtb_or_-> <out.dtimg>",
            file=sys.stderr,
        )
        return 2

    entries = []
    for ident, rev, path in specs:
        blob = open(path, "rb").read()
        if len(blob) < 4 or struct.unpack(">I", blob[:4])[0] != FDT_MAGIC:
            print(f"FEHLER: {path} hat keine DTB-Magic 0xd00dfeed", file=sys.stderr)
            return 1
        entries.append((ident, rev, blob))

    if not entries:
        print("no entries", file=sys.stderr)
        return 2

    page_size = 32
    entry_size = struct.calcsize(ENTRY_FMT)  # 32
    header_size = struct.calcsize(HEADER_FMT)  # 32
    entry_offset = header_size
    count = len(entries)
    if entry_size != 32:
        raise SystemExit(f"unexpected entry size: {entry_size}")

    data_start = entry_offset + entry_size * count
    cur = data_start
    meta = []
    for ident, rev, blob in entries:
        meta.append((len(blob), cur, ident, rev))
        cur += len(blob)

    out = bytearray()
    # header: magic,total_size,page_size(0x20),dt_entry_size(0x20),dt_entry_count,
    #         dt_entries_offset(0x20),header_field6(1000 wie Armada),version(0)
    out += struct.pack(HEADER_FMT, MAGIC, 0, page_size, entry_size, count, entry_offset, 1000, 0)
    assert len(out) == header_size

    for size, off, ident, rev in meta:
        id_u32 = be_u32_from_ascii4(ident)
        out += struct.pack(ENTRY_FMT, size, off, id_u32, rev, 0, 0, 0, 0)
    assert len(out) == data_start

    for _, _, blob in entries:
        out += blob

    struct.pack_into(">I", out, 4, len(out))  # total_size

    os.makedirs(os.path.dirname(out_path) or ".", exist_ok=True)
    with open(out_path, "wb") as f:
        f.write(out)

    # self-check
    with open(out_path, "rb") as f:
        b = f.read()
    hdr = struct.unpack_from(HEADER_FMT, b, 0)
    if hdr[0] != MAGIC or hdr[2] != 32 or hdr[3] != 32 or hdr[4] != count or hdr[6] != 1000:
        raise SystemExit("self-check failed")
    for i in range(count):
        eoff = hdr[5] + i * hdr[3]
        size, off, id_u32, rev, *_ = struct.unpack_from(ENTRY_FMT, b, eoff)
        if struct.unpack_from(">I", b, off)[0] != FDT_MAGIC:
            raise SystemExit(f"DTB magic missing at entry {i} offset {off}")
        name = struct.pack(">I", id_u32).decode("ascii", "ignore")
        print(f"entry{i}: id={name} rev=0x{rev:x} size={size} off={off} dtb_magic=0xd00dfeed")

    print(f"wrote {out_path} ({len(out)} bytes)")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
