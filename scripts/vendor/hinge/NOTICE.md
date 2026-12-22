# Vendored: hinge v0.3.1

Source: https://github.com/artemnovichkov/hinge
Tag: v0.3.1
Commit: 06cb720276281da7f1aadd3874acb0d0ae5eb2b5
License: MIT (see `LICENSE`)
Copyright (c) 2026 Artem Novichkov

Used only by `scripts/ci-screenshots.sh` on the GitHub Actions `xcode-27` runner,
to unfold the iPhone Duo simulator. `simctl` has no fold/pose command; this tool
posts the same vendor-defined HID event Device Hub's hinge slider sends
(usage page 0xFF61, usage 0x5B) via a helper compiled for the iOS Simulator and
spawned with `simctl spawn`. It is a private, undocumented interface and may
break in a future Xcode. We reviewed the two source files: they dispatch that
HID event and read the angle back from CoreMotion. They make no network calls
and touch no credentials.

Do not ship this in the iOS app. It is CI-only and never linked into AnyFinance.
