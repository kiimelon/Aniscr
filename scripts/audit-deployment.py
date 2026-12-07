#!/usr/bin/env python3

from pathlib import Path
import struct
import sys

def require(condition, message):
    if not condition:
        raise RuntimeError(message)

def version(number):
    return (
        number >> 16,
        (number >> 8) & 255,
        number & 255
    )

def format_version(v):
    return ".".join(map(str, v))

def members(path):

    data = path.read_bytes()

    require(
        data.startswith(b"!<arch>\n"),
        f"{path}: invalid archive format"
    )

    offset = 8

    while offset < len(data):

        header = data[offset:offset + 60]

        require(
            len(header) == 60 and
            header[58:60] == b"`\n",
            f"{path}: invalid member header"
        )

        name = header[:16].decode(
            "ascii", errors="replace"
        ).strip()

        size = int(header[48:58].strip())

        start = offset + 60
        end = start + size

        require(
            end <= len(data),
            f"{path}: truncated member"
        )

        body = data[start:end]

        if name.startswith("#1/"):

            length = int(name[3:])

            require(
                length <= len(body),
                f"{path}: invalid extended filename"
            )

            name = body[:length].rstrip(
                b"\0"
            ).decode("utf-8", errors="replace")

            body = body[length:]

        offset = end + (size % 2)

        if name.startswith("__.SYMDEF"):
            continue

        if name in ("/", "//", "/SYM64/"):
            continue

        yield name, body

def audit(path, target):

    count = 0
    versions = set()

    for name, body in members(path):

        label = f"{path.name}({name})"

        require(
            len(body) >= 32,
            f"{label}: invalid Mach-O member"
        )

        fields = struct.unpack_from(
            "<8I", body
        )

        magic, cpu, subtype, kind = fields[:4]
        ncmds, sizeofcmds = fields[4:6]

        require(
            magic == 0xfeedfacf,
            f"{label}: not 64-bit Mach-O"
        )

        require(
            cpu == 0x0100000c,
            f"{label}: not ARM64"
        )

        require(
            (subtype & 0x00ffffff) in (0, 1),
            f"{label}: unexpected CPU subtype"
        )

        require(
            kind == 1,
            f"{label}: not MH_OBJECT"
        )

        require(
            32 + sizeofcmds <= len(body),
            f"{label}: invalid load commands"
        )

        pos = 32
        end = 32 + sizeofcmds
        found = []

        for _ in range(ncmds):

            require(
                pos + 8 <= end,
                f"{label}: truncated load command"
            )

            cmd, size = struct.unpack_from(
                "<2I", body, pos
            )

            require(
                size >= 8 and pos + size <= end,
                f"{label}: invalid load command"
            )

            if cmd == 0x32:

                require(
                    size >= 24,
                    f"{label}: invalid build version"
                )

                platform, minimum = struct.unpack_from(
                    "<2I", body, pos + 8
                )

                require(
                    platform == 1,
                    f"{label}: not macOS"
                )

                found.append(version(minimum))

            elif cmd == 0x24:

                require(
                    size >= 16,
                    f"{label}: invalid legacy version"
                )

                minimum = struct.unpack_from(
                    "<I", body, pos + 8
                )[0]

                found.append(version(minimum))

            elif cmd in (0x25, 0x2f, 0x30):

                raise RuntimeError(
                    f"{label}: non-macOS deployment command"
                )

            pos += size

        require(
            bool(found),
            f"{label}: missing deployment information"
        )

        for v in found:

            require(
                v == target,
                f"{label}: deployment "
                f"{format_version(v)} != "
                f"{format_version(target)}"
            )

            versions.add(v)

        count += 1

    require(count > 0, f"{path}: no object members")

    print(
        f"{path.name}: "
        f"{count} objects, "
        f"macOS {','.join(format_version(v) for v in sorted(versions))}, "
        "ARM64 PASS"
    )

    return count

if __name__ == "__main__":

    parts = tuple(
        map(int, sys.argv[1].split("."))
    )

    target = parts + (0,) * (3 - len(parts))

    paths = []

    for value in sys.argv[2:]:

        p = Path(value)

        if p.is_dir():

            paths.extend(
                x for x in sorted(p.glob("*.a"))
                if x.is_file() and not x.is_symlink()
            )

        else:
            paths.append(p)

    require(paths, "No archives supplied")

    total = sum(
        audit(path, target)
        for path in paths
    )

    print("Archives:", len(paths))
    print("Object members:", total)
    print("===== STRICT DEPLOYMENT AUDIT: PASS =====")
