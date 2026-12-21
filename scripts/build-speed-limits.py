#!/usr/bin/env python3
"""Build the bundled UAE speed-limit data file from an OpenStreetMap extract.

    python -I scripts/build-speed-limits.py INPUT.osm.pbf OUTPUT.bin [--fixture] [--bbox minlat,minlon,maxlat,maxlon]
                                                              [--swift FILE.swift]

Requires pyosmium (pip install osmium). Source data: Geofabrik gcc-states-latest.osm.pbf (covers all GCC
states, so ways are clipped to the UAE bounding box). Speed limits (c) OpenStreetMap contributors (ODbL).

Selection: ways with a `highway` tag and a numeric `maxspeed` (same rules as SpeedLimitParser.parseMaxspeed in
PatrolCore: "80", "80 km/h", "kmh", "kph", "40 mph" -> km/h; none/signals/walk/lists are ignored).
Geometry: Douglas-Peucker (~5 m), coordinates quantised to 1e-5 deg, zigzag-varint delta encoded.

File format (little endian), version 1, read by BundledSpeedLimitData.swift:
  header (24 bytes): magic "PSLB", u8 version, u8 tileSizeCode (0 => 0.01 deg), u16 reserved,
                     i64 dataDate (unix seconds, from the pbf timestamp), u32 wayCount (distinct ways),
                     u32 tileCount
  index (tileCount x 16 bytes, sorted by (y, x)): i32 x, i32 y, u32 offset, u32 length
        x = floor(lon / 0.01), y = floor(lat / 0.01); offset is relative to the end of the index
  tile blobs: varint wayCount, then per way:
        varint osmId, u8 maxspeedKmh, u8 highwayClass, varint nameLen + UTF-8 name,
        varint pointCount, first point zigzag(lat1e5), zigzag(lon1e5), then zigzag deltas per point
Tile blobs are not compressed individually (Foundation on Linux has no zlib); the IPA is compressed anyway.
A way is stored in every 0.01 deg tile its (simplified) geometry touches.
"""
import argparse
import math
import struct
import sys

HIGHWAY_CLASSES = [
    "", "motorway", "trunk", "primary", "secondary", "tertiary", "unclassified", "residential",
    "service", "living_street", "motorway_link", "trunk_link", "primary_link", "secondary_link",
    "tertiary_link", "road",
]
UAE_BBOX = (22.5, 51.4, 26.2, 56.5)  # minlat, minlon, maxlat, maxlon
TILE = 0.01
Q = 1e5
SIMPLIFY_M = 5.0
M_PER_DEG = 111_320.0


def parse_maxspeed(raw):
    s = raw.strip().lower()
    digits = ""
    i = 0
    while i < len(s) and s[i] in "0123456789":
        digits += s[i]
        i += 1
    if not digits:
        return None
    value = int(digits)
    if value <= 0:
        return None
    unit = s[i:].strip(" \t")
    if unit in ("", "km/h", "kmh", "kph"):
        return value
    if unit == "mph":
        return int(math.floor(value * 1.609344 + 0.5))
    return None


def simplify(pts, tol_m):
    """Douglas-Peucker on (lat, lon) degrees using a local metric projection. Keeps endpoints."""
    if len(pts) <= 2:
        return pts
    cos_lat = math.cos(math.radians(pts[0][0]))
    xy = [((lo * M_PER_DEG * cos_lat), (la * M_PER_DEG)) for la, lo in pts]
    keep = [False] * len(pts)
    keep[0] = keep[-1] = True
    stack = [(0, len(pts) - 1)]
    while stack:
        a, b = stack.pop()
        ax, ay = xy[a]
        bx, by = xy[b]
        dx, dy = bx - ax, by - ay
        len2 = dx * dx + dy * dy
        best, idx = -1.0, -1
        for i in range(a + 1, b):
            px, py = xy[i]
            if len2 == 0:
                d = math.hypot(px - ax, py - ay)
            else:
                t = max(0.0, min(1.0, ((px - ax) * dx + (py - ay) * dy) / len2))
                d = math.hypot(px - (ax + t * dx), py - (ay + t * dy))
            if d > best:
                best, idx = d, i
        if best > tol_m:
            keep[idx] = True
            stack.append((a, idx))
            stack.append((idx, b))
    return [p for p, k in zip(pts, keep) if k]


def varint(n):
    out = bytearray()
    while True:
        b = n & 0x7F
        n >>= 7
        if n:
            out.append(b | 0x80)
        else:
            out.append(b)
            return bytes(out)


def zigzag(n):
    return (n << 1) ^ (n >> 63) if n < 0 else n << 1


def tiles_of(points_q):
    """Tiles touched by a polyline given in 1e-5 integer units (sampled finely along each segment)."""
    t = int(round(TILE * Q))
    out = set()
    for la, lo in points_q:
        out.add((lo // t, la // t))
    for (la1, lo1), (la2, lo2) in zip(points_q, points_q[1:]):
        span = max(abs(la2 - la1), abs(lo2 - lo1))
        n = span // 100 + 1  # a sample every ~1e-3 deg (~110 m) at most
        for k in range(1, n):
            la = la1 + (la2 - la1) * k // n
            lo = lo1 + (lo2 - lo1) * k // n
            out.add((lo // t, la // t))
    return out


def encode_way(osm_id, speed, hclass, name, points_q):
    b = bytearray()
    b += varint(osm_id)
    b.append(min(speed, 255))
    b.append(hclass)
    nb = name.encode("utf-8")[:120]
    # do not cut a UTF-8 sequence in half
    nb = nb.decode("utf-8", "ignore").encode("utf-8")
    b += varint(len(nb)) + nb
    b += varint(len(points_q))
    pla, plo = 0, 0
    for la, lo in points_q:
        b += varint(zigzag(la - pla)) + varint(zigzag(lo - plo))
        pla, plo = la, lo
    return bytes(b)


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("input")
    ap.add_argument("output")
    ap.add_argument("--bbox", help="minlat,minlon,maxlat,maxlon (default: UAE)")
    ap.add_argument("--fixture", action="store_true",
                    help="small test fixture: bbox defaults to a patch of Jumeirah, Dubai")
    ap.add_argument("--swift", help="also write a Swift file embedding the output as base64 (tests)")
    args = ap.parse_args()

    import osmium  # imported late so --help works without it

    if args.bbox:
        bbox = tuple(float(v) for v in args.bbox.split(","))
    elif args.fixture:
        bbox = (25.198, 55.232, 25.212, 55.248)
    else:
        bbox = UAE_BBOX
    min_lat, min_lon, max_lat, max_lon = bbox

    data_date = 0
    reader = osmium.io.Reader(args.input)
    ts = reader.header().get("osmosis_replication_timestamp")
    reader.close()
    if ts:
        import calendar
        import time
        data_date = calendar.timegm(time.strptime(ts, "%Y-%m-%dT%H:%M:%SZ"))
    else:
        print("warning: pbf has no replication timestamp, data date = 0", file=sys.stderr)

    # nodes are read only to fill the location cache; the filters then pass highway ways only
    fp = osmium.FileProcessor(args.input, osmium.osm.NODE | osmium.osm.WAY).with_locations() \
        .with_filter(osmium.filter.EntityFilter(osmium.osm.WAY)) \
        .with_filter(osmium.filter.KeyFilter("highway"))
    tiles = {}  # (x, y) -> [bytes]
    ways_total = ways_kept = 0
    for w in fp:
        ways_total += 1
        ms = w.tags.get("maxspeed")
        hw = w.tags.get("highway")
        if ms is None or hw is None:
            continue
        speed = parse_maxspeed(ms)
        if speed is None:
            continue
        pts = []
        try:
            for n in w.nodes:
                if n.location.valid():
                    pts.append((n.lat, n.lon))
        except osmium.InvalidLocationError:
            continue
        if len(pts) < 2:
            continue
        # clip: keep ways with at least one node inside the bbox (the PBF covers the whole GCC)
        if not any(min_lat <= la <= max_lat and min_lon <= lo <= max_lon for la, lo in pts):
            continue
        pts = simplify(pts, SIMPLIFY_M)
        pq = [(int(round(la * Q)), int(round(lo * Q))) for la, lo in pts]
        # drop consecutive duplicates created by quantisation
        dedup = [pq[0]]
        for p in pq[1:]:
            if p != dedup[-1]:
                dedup.append(p)
        if len(dedup) < 2:
            continue
        hclass = HIGHWAY_CLASSES.index(hw) if hw in HIGHWAY_CLASSES else 0
        blob = encode_way(w.id, speed, hclass, w.tags.get("name", ""), dedup)
        ways_kept += 1
        for key in tiles_of(dedup):
            tiles.setdefault(key, []).append(blob)

    ordered = sorted(tiles.keys(), key=lambda k: (k[1], k[0]))
    body = bytearray()
    index = bytearray()
    for (x, y) in ordered:
        blobs = tiles[(x, y)]
        payload = varint(len(blobs)) + b"".join(blobs)
        index += struct.pack("<iiII", x, y, len(body), len(payload))
        body += payload
    header = b"PSLB" + struct.pack("<BBHqII", 1, 0, 0, data_date, ways_kept, len(ordered))
    with open(args.output, "wb") as f:
        f.write(header + index + body)
    size = len(header) + len(index) + len(body)
    print(f"highway ways read: {ways_total}; kept with numeric maxspeed in bbox: {ways_kept}; "
          f"tiles: {len(ordered)}; bytes: {size}; data date (unix): {data_date}")

    if args.swift:
        import base64
        with open(args.output, "rb") as f:
            b64 = base64.b64encode(f.read()).decode()
        lines = [b64[i:i + 100] for i in range(0, len(b64), 100)]
        with open(args.swift, "w", newline="\n") as f:
            f.write("// Generated by scripts/build-speed-limits.py --fixture --swift. Do not edit.\n")
            f.write("// Speed limits (c) OpenStreetMap contributors (ODbL).\n")
            f.write("import Foundation\n\n")
            f.write("enum SpeedLimitFixture {\n    static let base64 = \"\"\"\n")
            for ln in lines:
                f.write("        " + ln + "\n")
            f.write("        \"\"\"\n    static var data: Data {\n"
                    "        Data(base64Encoded: base64.replacingOccurrences(of: \"\\n\", with: \"\"))!\n    }\n}\n")


if __name__ == "__main__":
    main()
