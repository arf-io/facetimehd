# facetimehd, the Arf! Arch! fork

## What this fork is and is not

This is the [facetimehd](https://github.com/patjak/facetimehd) Linux driver for the FaceTime HD
camera (Broadcom 1570, on the PCIe bus) with one patch for Arf! Arch!, a distribution of Arch Linux
for Intel Macs. It is not part of the upstream project, and upstream does not support it. Report
problems with it in [this fork's issues](https://github.com/arf-io/facetimehd/issues), not upstream.

It exists so that the patch is kept as a commit on upstream's history, built on every change, and
carried to upstream's next release, instead of living only as a file beside a package recipe.

## Original intent

The patch is there so that the camera keeps working on a kernel that refuses *debugfs*, a virtual
file system in which kernel drivers put files for their developers.

**What the code shows.** The driver uses debugfs for one thing: `fthd_debugfs_init()` in
`fthd_debugfs.c` makes the folder `facetimehd/<PCI device name>` with seven files that show the
firmware's channels and one file, `debug`, that sends debug commands to the firmware. The camera's
video device does not go through any of them. In 0.7.2, `fthd_pci_probe()` in `fthd_drv.c` called
this function last, after the video device had been registered, and treated its failure like a failure
of the camera: it unregistered the video device, stopped the firmware, released the hardware and
returned the error.

**Who refuses it.** In the mainline kernel (`fs/debugfs/inode.c`, read on 2026-12-28), creating a
debugfs folder returns `-EPERM` when debugfs is switched off: the kernel was built without
`CONFIG_DEBUG_FS_ALLOW_ALL` and the command line does not say `debugfs=on`, or it says
`debugfs=off`. Arch's `linux-hardened` configuration had `CONFIG_DEBUG_FS_ALLOW_NONE=y` on the same
day.

**The patch author's stated reason**, from the header of the distribution's patch and the commit
message: on linux-hardened the camera did not start ("probe with driver facetimehd failed with error
-1"), over a folder that only the driver's developers read, and nothing to do with that folder may
stop the camera. The error text is the author's observation; it agrees with the code (`-EPERM` is -1),
but it has not been reproduced for this document.

**Upstream since 0.7.2.** Upstream's `master` has commit `901c90f` ("Fix probe failure when debugfs is
disabled", 2026-10-29), which is in no release tag yet. It makes `fthd_debugfs_init()` return success
for `-ENODEV`, which a kernel built without debugfs returns. It still passes `-EPERM` on, so the probe
still fails where debugfs is switched off. The patch is therefore still needed with it. A trial merge
of the patch onto `master` as of that day had no conflict.

## The modification

One patch: **`drv: keep the camera working where debugfs is refused`**.

`fthd_drv.c`, in `fthd_pci_probe()`:

- A failure of `fthd_debugfs_init()`, whatever the error, no longer fails the probe. The driver logs
  "no debugfs; the camera works without it" and the probe returns success.
- The error label `fail_v4l2`, which only this failure used, is removed with its call of
  `fthd_v4l2_unregister()`. The other error paths are unchanged.

No other file changes. `fthd_debugfs.c` stays upstream's. After a refusal `dev_priv->debugfs` is still
NULL (the structure is allocated zeroed and the field is only set on success), and the removal path's
`debugfs_remove_recursive()` accepts NULL.

Where debugfs is allowed, the driver behaves as upstream's does.

## How the patch is verified

- The [build job](.github/workflows/arf-build.yml) compiles the driver against the headers of Arch's
  `linux` and `linux-lts` kernels, with compiler warnings as errors, checks the module's information
  and runs the kernel's `checkpatch.pl` on the patch. What it runs is described in
  [arf/ci/README.md](arf/ci/README.md).
- It runs the distribution's [checks of the patch](arf/tests/README.md) against both kernels' headers:
  they read in `fthd_drv.c` that a debugfs failure does not fail the probe, and compile the files the
  package installs.
- **No test runs the driver.** Nothing loads the module or checks the behaviour with debugfs refused or
  allowed. The camera needs the hardware, which GitHub's runners do not have. A passing build says
  that the code compiles and reads as described, not that the camera works.
- This repository holds no record of a run of the patched driver on a camera.

## How a new upstream tag is taken

The workflow [arf take upstream](.github/workflows/arf-take-upstream.yml) looks for a new upstream tag
every day, and can be started by hand, also for one named tag. It replays the patch on the tag with
[arf-forks](https://github.com/arf-io/arf-forks), runs the build job's script on the result, and
publishes the release `<tag>-arf-<N>` when all of that passed. When a step fails, nothing is published
and the run fails; its artifact `arf-result` says which step it was, and [AGENTS.md](AGENTS.md) says how
the patch is adapted then.

The job that publishes runs nothing of this repository: it makes the release commit again from the same
tag and date, and publishes it only when it is the very commit that was built. The file is the same in
every Arf! Arch! fork and comes from the program's repository (`fork/arf-take-upstream.yml`); here it has
its time of day and the release of the program filled in.

## Lines, releases and tags

The fork has two *lines* (long-lived branches):

- `main` is what Arf! Arch! ships.
- `next` takes the tags of future releases.

Upstream has one line of releases, with tags such as `0.7.0.3` and `0.7.2`. The `series` pattern in
[arf/fork.toml](arf/fork.toml) takes the first number of a tag, so that all releases so far are one
series and every new `0.x` tag goes to `main`; a tag whose first number differs (`1.0`) would go to
`next`, until a person moves `main` to it.

A *release* of the fork is a tag `<upstream tag>-arf-<build>`, for example `0.7.2-arf-2`, that a
line's history bears out: its commit is on the line's first-parent chain and has two parents: first
the line's previous head, second the upstream tag with the patch commits replayed on it (the
*series*). Its content is upstream's tag, plus the patches, plus the fork's own files. A line
therefore only moves forward (fast-forward) and is never force-pushed. A tag of that form that the
history does not bear out is a *stray* and releases nothing (the program's model says how it tells).

Release `0.7.2-arf-<N>` is the distribution's package `facetimehd-dkms` version `0.7.2-<N>`. The first
build number for 0.7.2 is 2, because the package was at release 1.1 when the fork began to number
releases.

The fork's own files are `ARF-README.md`, the fork's agents file (`AGENTS.md`, or `AGENTS-override.md`
once upstream has an `AGENTS.md` of its own), everything under `arf/`, `.github/README.md`
and `.github/workflows/arf-*.yml`. They live on the line itself and are never part of the series.

`master` is upstream's default branch, kept as upstream's: nothing of the fork is committed to it, and
nothing in this fork updates it automatically.

To read the history (with release 0.7.2-arf-2 as the example):

```sh
git log --first-parent main           # releases and changes to the fork's files, then older history
git log 0.7.2..0.7.2-arf-2^2          # the patches of a release, one commit each
git diff 0.7.2 0.7.2-arf-2            # everything the release changes against upstream
```

## How a new upstream tag is taken

The program `arf-forks` replays the series on the new tag and builds the release commit as a
candidate. The candidate is built before it is published: the line and the tag are pushed together.
When a patch conflicts, the program stops and reports the patch and the files. A person or a coding
agent then adapts the series and hands it back in. The rules for that are in [AGENTS.md](AGENTS.md).

## Change log

Newest first. The entries are written by `arf-forks` at each release.

<!-- arf:changelog -->
- **0.7.2-arf-2** (2026-12-28): upstream 0.7.2; 1 patch
