# facetimehd, the Arf! Arch! fork

This is a fork of [facetimehd](https://github.com/patjak/facetimehd), the Linux driver for the FaceTime
HD camera, for Arf! Arch!, a distribution of Arch Linux for Intel Macs. It carries one patch: the
camera keeps working on a kernel that refuses debugfs, such as linux-hardened.

It is not part of the upstream project and upstream does not support it. Report problems with it
[here](https://github.com/arf-io/facetimehd/issues), not upstream. Upstream's own description of the
driver is in [README.md](../README.md).

- What is changed and why, and how releases are numbered: [ARF-README.md](../ARF-README.md).
- Rules for coding agents and people who adapt the patch: [AGENTS.md](../AGENTS.md).

The license is upstream's: GPL-2.0-only, see [LICENSE](../LICENSE).
