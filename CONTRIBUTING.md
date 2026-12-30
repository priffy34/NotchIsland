# Contributing / Вклад в проект

Thanks for helping improve NotchIsland! Спасибо за вклад.

## Get started

- Use an Apple Silicon Mac and Xcode or Command Line Tools with a macOS 15.4+ SDK.
- Fork the repository, create a focused branch, and keep each change easy to review.
- Run `./Tests/check.sh` and `./build.sh`. Run the additional suites listed in the [user guide](docs/USAGE.en.md#build-from-source) for the module you changed. Test hardware and notch-specific changes on a real MacBook when available.
- Submit a pull request with the problem, the solution, exact tested macOS/hardware, and screenshots or logs if useful. Do not include real clipboard data, song history, personal file paths or credentials.

## Design and engineering

- Preserve the native SwiftUI/AppKit design, accessibility and reduce-motion behavior.
- Prefer event-driven work and bounded caches. Stop unnecessary work when hidden or suspended.
- Preserve user files, settings and optional permission choices. Avoid unrelated dependencies and settings changes.
- Update both [Russian](README.md) and [English](README.en.md) documentation and localization where needed.

## Bug reports

Use [Issues](https://github.com/priffy34/NotchIsland/issues/new/choose). Include version, hardware, macOS, steps, expected behavior and actual behavior. Do not attach confidential data. Security-sensitive issues should be reported privately where GitHub provides a private reporting option, not in public issue details.
