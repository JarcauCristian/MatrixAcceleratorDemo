# First reproducible V80 SoC source baseline

The local development host and a clean Linux build-server checkout both
tested demo commit `cde5fb197921d6a4e3705e8f402977924eaf7abe` with Bender
0.30.0 and pyslang 12.3.0. The local run could reuse Git objects from
sibling repositories. The server had only the demo clone and fetched the
11 revisions in `scripts/v80/rtl.lock` directly.

| Check | Local | Build server |
|---|---:|---:|
| `python3 -B tests/test_v80_sources.py` | Pass | Pass |
| Distinct source paths | 399 | 399 |
| `make v80_elaborate` | Pass | Pass |
| Elaboration errors / warnings | 0 / 20 | 0 / 20 |

Both runs verified the CVA6, accelerator and XIF instances under `soc_tb`,
64-bit register reads, 256-bit AXI and the eight-bank PolyMem dimensions.
See [the procedure and warning breakdown](v80-elaboration.md).

## Reproduce the input comparison

After generating the list, run this from the checkout root. The digest
covers ordered source entries and contents, defines and include directory
names. It omits comments, the machine-specific root path and the contents
of indirectly included headers. The Git pins identify those headers.

```sh
python3 - <<'PY'
from pathlib import Path
import hashlib

root = Path.cwd()
digest = hashlib.sha256()
for line in (root / "runs/v80/soc.f").read_text().splitlines():
    if line.startswith("//"):
        continue
    digest.update(line.replace(str(root) + "/", "").encode() + b"\0")
    if not line.startswith("+"):
        digest.update(hashlib.sha256(Path(line).read_bytes()).digest())
print(digest.hexdigest())
PY
```

Both runs returned
`5c2837d25c45551660b035281d17b937139a3d11b9f04c60b9496ea2ea7f73e8`.
This is a static simulation baseline using the generated behavioral memory
model. Functional, synthesis and board results remain open.
