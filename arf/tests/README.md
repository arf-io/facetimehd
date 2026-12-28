# The distribution's checks of the patch

`test_distribution.py` checks what Arf! Arch!'s `facetimehd-dkms` package counts on in this fork. The
[build job](../ci/README.md) runs it once against each kernel it builds for.

| check | what it protects in the distribution |
| ----- | ------------------------------------ |
| the tree has `fthd_drv.c`, `dkms.conf`, `Makefile` | the files the package takes are there |
| debugfs does not decide whether the camera starts | the camera starts where debugfs is refused (`linux-hardened` answers `-EPERM`) |
| a failure before it still takes everything back | the patch leaves the other error paths of the probe alone |
| `dkms.conf` names the module `facetimehd` | DKMS builds and installs the module under that name |
| the `Makefile` builds nothing from the fork's own folders | the package's module has nothing of `arf/` or `.github/` in it |
| a kernel to compile for; the files the package installs compile | `dkms.conf`, the `Makefile` and the `.c` and `.h` files alone give `facetimehd.ko` |

The first two driver checks read the source text. Nothing here loads the module.

## Locally

From the top of a checkout, with the headers of a kernel installed:

```sh
python3 -B arf/tests/test_distribution.py . /usr/lib/modules/<release>/build
```

Without the second argument it takes `KERNEL_BUILD`, or else the running kernel's build folder. It
copies the files it compiles into a temporary folder and writes nothing into the checkout.
