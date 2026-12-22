# Third-party notices

AnyFinance is licensed under the GNU Affero General Public License v3.0 (see [`LICENSE`](LICENSE) and [`NOTICE`](NOTICE)). It uses the third-party components below, which remain under their own licenses.

## Plaid LinkKit (Plaid Link for iOS)

- **Source:** <https://github.com/plaid/plaid-link-ios-spm>, a Swift Package Manager wrapper around the binary `LinkKit` XCFramework published with the [plaid-link-ios](https://github.com/plaid/plaid-link-ios) releases.
- **Version:** pinned in [`ios/project.yml`](ios/project.yml).
- **How it is used:** Swift Package Manager fetches LinkKit at build time. It is **not redistributed in this repository**: no LinkKit source or binary is checked in. Only the app target links it, and only `LinkKitPresenter` imports it.
- **License and terms:** LinkKit is subject to Plaid's SDK license (the Plaid repositories above carry an MIT license file) and to Plaid's developer terms: <https://plaid.com/legal/>. LinkKit is a closed-source binary and is not covered by AnyFinance's AGPL-3.0 license. If you build or distribute AnyFinance, you are responsible for complying with Plaid's terms for your own Plaid account.

## hinge v0.3.1

- **Source:** <https://github.com/artemnovichkov/hinge>, tag `v0.3.1`.
- **Location:** vendored in [`scripts/vendor/hinge`](scripts/vendor/hinge), with its license in [`scripts/vendor/hinge/LICENSE`](scripts/vendor/hinge/LICENSE) and provenance in [`scripts/vendor/hinge/NOTICE.md`](scripts/vendor/hinge/NOTICE.md).
- **How it is used:** CI only. `scripts/ci-screenshots.sh` uses it to unfold the iPhone Duo simulator for screenshots. It is never linked into or shipped with the app.
- **License:** MIT. Copyright (c) 2026 Artem Novichkov.

```
MIT License

Copyright (c) 2026 Artem Novichkov

Permission is hereby granted, free of charge, to any person obtaining a copy
of this software and associated documentation files (the "Software"), to deal
in the Software without restriction, including without limitation the rights
to use, copy, modify, merge, publish, distribute, sublicense, and/or sell
copies of the Software, and to permit persons to whom the Software is
furnished to do so, subject to the following conditions:

The above copyright notice and this permission notice shall be included in all
copies or substantial portions of the Software.

THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE
SOFTWARE.
```

## swift-snapshot-testing 1.19.7

- **Source:** <https://github.com/pointfreeco/swift-snapshot-testing>, version `1.19.7`, pinned in [`ios/project.yml`](ios/project.yml).
- **How it is used:** tests only. It is a dependency of the `AnyFinanceTests` target, fetched by Swift Package Manager at build time, and compares the snapshot tests in [`ios/AnyFinanceTests/Snapshots`](ios/AnyFinanceTests/Snapshots) against their baseline images. It is **not redistributed in this repository** and is never linked into or shipped with the app.
- **License:** MIT. Copyright (c) 2019 Point-Free, Inc.

```
MIT License

Copyright (c) 2019 Point-Free, Inc.

Permission is hereby granted, free of charge, to any person obtaining a copy
of this software and associated documentation files (the "Software"), to deal
in the Software without restriction, including without limitation the rights
to use, copy, modify, merge, publish, distribute, sublicense, and/or sell
copies of the Software, and to permit persons to whom the Software is
furnished to do so, subject to the following conditions:

The above copyright notice and this permission notice shall be included in all
copies or substantial portions of the Software.

THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE
SOFTWARE.
```
