#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
mkdir -p .build
swiftc -module-cache-path .build/modules -parse-as-library Tests/Icon.swift -o .build/RenderIcon
.build/RenderIcon
iconutil -c icns .build/Lyra.iconset -o Lyra.icns
cp .build/Lyra.iconset/icon_256x256.png Lyra.png
iconutil -c icns .build/LyraDark.iconset -o LyraDark.icns
if [[ -d Windows/Lyra ]]; then
    for name in Lyra LyraDark; do
        d=.build/$name.iconset
        python3 - "$d" "Windows/Lyra/$name.ico" <<'PY'
import pathlib, struct, sys
root = pathlib.Path(sys.argv[1])
entries = [(n, (root / ("icon_32x32@2x.png" if n == 64 else f"icon_{n}x{n}.png")).read_bytes())
           for n in (16, 32, 64, 128, 256)]
header = struct.pack("<HHH", 0, 1, len(entries))
payload = b""
for n, data in entries:
    header += struct.pack("<BBBBHHII", n % 256, n % 256, 0, 0, 1, 32, len(data), 6 + 16 * len(entries) + len(payload))
    payload += data
pathlib.Path(sys.argv[2]).write_bytes(header + payload)
PY
    done
fi
