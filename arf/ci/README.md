# Building and checking the fork

`build.sh` builds the module against Arch's kernel headers and checks the patches. It is what the
`build` check runs ([arf-build.yml](../../.github/workflows/arf-build.yml)), in an
`archlinux:base-devel` container.

## Locally

On Arch Linux, with `base-devel` installed, from the top of a checkout with its full history:

```sh
arf/ci/build.sh --deps | sudo pacman -S --needed -
arf/ci/build.sh [BUILD_DIR]        # default: _arf-build
```

It builds copies of the work tree, uncommitted changes included, and writes only into `BUILD_DIR`.
It does not install or load anything, and the running kernel does not matter: it builds for the
kernels of the installed `linux-headers` and `linux-lts-headers` packages. The only network use is
`git ls-remote` of upstream, to find the upstream tag that the patches are on. `ARF_BASE=<commit>`
names that commit instead.

## What it runs

| result | what it is |
| ------ | ---------- |
| `patch checks against linux`, `patch checks against linux-lts` | the checks of [arf/tests](../tests/README.md), with the count that passed; they run before the builds |
| `build against linux`, `build against linux-lts` | the module, out of tree, with compiler warnings as errors (`KCFLAGS=-Werror`); a warning of `modpost` fails it too |
| `modinfo for linux`, `modinfo for linux-lts` | `modinfo` reads the built module, and its `vermagic` is that of the kernel it was built for |
| `checkpatch` | the kernel's `scripts/checkpatch.pl`, from the headers package, on everything that differs from the upstream tag apart from the fork's own files |

`checkpatch` judges style. Its findings, errors and warnings alike, are printed and listed as
`report`; they do not fail the run. It does fail when the check could not be made.

The status is 0 only when everything that was run passed or was only reported. A missing headers
package is listed as `not run` and fails the run. A package that only provides the name, such as
`linux-t2-headers` for `linux-headers`, is another kernel and counts as missing. The logs are in
`BUILD_DIR/logs/`.

## What it does not run

- **Loading the module and the camera.** Both need the hardware. The summary says so every time, and a
  passing run does not say that the camera works.
- A test of the patch's behaviour when it runs. The checks of [arf/tests](../tests/README.md) read the
  source and compile it; none of them loads the module.
