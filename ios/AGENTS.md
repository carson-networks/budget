# ios/

The OpenPersonalFinance iPhone app, its FinanceKit background delivery extension, and the `OpenPersonalFinanceKit` Swift package. Xcode 27.2, Swift 6.4, SwiftUI, iOS 27.

Before writing or reviewing Swift here, read:

- [best-practices.md](best-practices.md): layout, package targets and import boundaries, concurrency, views and models, networking, storage, testing.
- [docs/financekit-ios.md](../docs/financekit-ios.md): iOS app and background delivery design decisions.
- [docs/financekit-sync.md](../docs/financekit-sync.md): server sync contract, mapping rules, and ownership.

Checks before a PR, from this folder. The build has a zero-warning rule: any warning fails `make lint`, `make build` or `make test`.

```bash
make format
make lint
make test
```
