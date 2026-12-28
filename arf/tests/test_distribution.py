#!/usr/bin/env python3
"""What the distribution's facetimehd-dkms counts on in the fork: the camera starts where debugfs is
refused (linux-hardened answers -EPERM), the files the package takes are there and are the driver's,
and the driver compiles for a kernel (KERNEL_BUILD: its build folder, default the running one's).
    python3 arf/tests/test_distribution.py TREE [KERNEL_BUILD]"""
import os
import re
import shutil
import subprocess
import sys
import tempfile
from pathlib import Path

results = []


def check(name, ok, detail=""):
    results.append(bool(ok))
    print(("PASS  " if ok else "FAIL  ") + name + ("" if ok or not detail else f"\n      {str(detail)[:600]}"))


def finish():
    print(f"\n{sum(results)}/{len(results)} passed")
    sys.exit(0 if results and all(results) else 1)


if len(sys.argv) not in (2, 3):
    sys.exit(__doc__)
TREE = Path(sys.argv[1]).resolve()


def need(name):
    """A file of the fork's tree; without it there is nothing to check."""
    path = TREE / name
    check(f"the tree has {name}", path.is_file(), path)
    if not path.is_file():
        finish()
    return path


driver = need("fthd_drv.c").read_text()
call = re.search(r"if \(fthd_debugfs_init\(dev_priv\)\)\s*\n(.*?)\n\s*return 0;", driver, re.S)
check("debugfs does not decide whether the camera starts", call is not None and "goto" not in call[1]
      and re.search(r"ret\s*=\s*fthd_debugfs_init", driver) is None, call[0] if call else "no such call")
check("a failure before it still takes everything back",
      re.search(r"ret = fthd_v4l2_register\(dev_priv\);\s*if \(ret\)\s*goto fail_firmware;", driver) is not None)
conf = need("dkms.conf").read_text()
check("dkms.conf names the module facetimehd", "facetimehd" in conf)
makefile = need("Makefile").read_text()
check("the Makefile builds nothing from the fork's own folders", not re.search(r"\barf/|\.github", makefile))

kernel = Path(sys.argv[2] if len(sys.argv) > 2 else os.environ.get("KERNEL_BUILD",
              f"/usr/lib/modules/{os.uname().release}/build"))
check(f"a kernel to compile for ({kernel})", (kernel / "Makefile").is_file())
if (kernel / "Makefile").is_file():
    with tempfile.TemporaryDirectory() as d:
        # what the package installs, and nothing else
        for f in [TREE / "dkms.conf", TREE / "Makefile", *TREE.glob("*.[ch]")]:
            shutil.copy(f, d)
        r = subprocess.run(["make", "-C", str(kernel), f"M={d}", "modules"], capture_output=True, text=True)
        check("the files the package installs compile into facetimehd.ko",
              r.returncode == 0 and (Path(d) / "facetimehd.ko").is_file(), (r.stdout + r.stderr)[-2000:])
finish()
