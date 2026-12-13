---
name: Photoshop compatibility report
about: Report a working or failing Photoshop release on Linux
title: "[Compatibility] Photoshop "
---

Include successes and failures. Mark anything you skipped as untested.

- Photoshop release and full file version from `./bin/photoshop-cl versions`
- Project commit or release, Wine version and fresh or existing prefix
- Distribution, desktop, X11/XWayland or native Wayland, GPU and driver
- Installer, sign-in, launch, quit and relaunch
- Selected version's `gpu-test` and sniffer exit status
- Layered PSD and PNG test from `tools/photoshop-smoke.jsx`
- Other features tested, including plug-ins and tablet input
- Steps to reproduce, expected behaviour, observed behaviour and any error code

Share only relevant redacted log lines. Remove usernames, local paths, account
details, tokens and document names. Do not upload Adobe binaries or Wine prefixes.
