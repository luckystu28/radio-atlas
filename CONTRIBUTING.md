# Contributing to Radio Atlas

Thanks for helping improve Radio Atlas. Bug reports, data corrections, documentation, and code contributions are welcome.

## Report a bug or suggest a feature

Search [existing issues](https://github.com/luckystu28/radio-atlas/issues) first. If the problem hasn't been reported, [open an issue](https://github.com/luckystu28/radio-atlas/issues/new/choose) and use the appropriate template. For a data correction, include the frequency, callsign if available, state, county, and a public source for the correct information.

Remove personal location information and other private details from logs, screenshots, and exported files.

## Development setup

Install Flutter 3.50.4 stable and the Android SDK (or Xcode on macOS for iOS).

```bash
git clone https://github.com/luckystu28/radio-atlas.git
cd radio-atlas
flutter pub get
flutter run
```

## Submit a change

1. For a larger change, open an issue first to discuss the approach.
2. Create a branch from `main`, for example `git switch -c fix/map-tiles`.
3. Keep the change focused and add or update tests for behavior changes.
4. Format the Dart files you changed and run the checks:

   ```bash
   dart format lib test
   flutter analyze
   flutter test
   ```

5. Open a pull request against `main` and fill out the template. Include screenshots for UI changes.
6. Add a label such as `feature`, `enhancement`, `bug`, `fix`, `chore`, `maintenance`, `ci`, or `docs` so the change appears in the release notes. Maintainers can add labels if you don't have permission.

Pull requests must pass the **Analyze & test** CI check before merging. Don't commit build outputs, downloaded source dumps, signing keys, or other secrets.

## Data changes

Only contribute data that can be redistributed. Document any new source and its license or terms in [DATA_SOURCES.md](DATA_SOURCES.md). See [tools/catalog/README.md](tools/catalog/README.md) to rebuild the bundled catalog and [tools/pack_builder/README.md](tools/pack_builder/README.md) to build custom packs.

## License

By submitting a contribution, you agree that your code is licensed under the project's [GNU General Public License v3.0](LICENSE). Third-party data must remain under compatible terms and be documented separately.
