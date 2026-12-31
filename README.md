# UIM Software

This repository contains independent D applications and shared libraries. The root DUB package retains the name `uim-platform` for compatibility. Building the root library does not build every application.

| Entry point | Purpose |
| --- | --- |
| [core](core/dub.sdl) | Shared library. Sibling packages use `dependency "core" path="../core"`. |
| [service](service/dub.sdl) | Compatibility package exposed as `uim-platform:service` through the root. |
| [apm](apm/README.md) | Application portfolio assessment. |
| [asset-performance](asset-performance/README.md) | Asset performance management, with its own backend. |

Run DUB from the directory containing the relevant manifest. For example, with LDC and DUB installed:

```sh
(cd core && dub test --compiler=ldc2)
(cd apm && dub describe --compiler=ldc2)
(cd asset-performance/backend && dub build --compiler=ldc2)
```

Dependency resolution requires registry access or a populated local cache. See each application's README for configuration and native dependencies. Generate libraries and executables locally. Keep generated binaries out of Git.

Run `python3 tools/check_packages.py` from the repository root for the offline manifest and build output checks.
