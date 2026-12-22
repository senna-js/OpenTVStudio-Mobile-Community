# Contributing to OpenTV Studio Mobile

Thank you for helping build a native, open-source creative studio for iPhone and iPad. Developers, filmmakers, designers, translators, documentation writers and testers are welcome. You do not need a paid AI account to contribute. This is an independent alpha-stage port, not an official OpenTV release.

## Find work

- Report a bug or browse existing issues from the repository’s **Issues** tab. Search before opening duplicates.
- Small, valuable first contributions: accessibility labels, Indonesian/English documentation, offline fixture improvements, iPhone/iPad layout fixes, regression tests and clearer error messages.
- Larger contributions: physical-device render validation, robust GLB import, upstream project compatibility, improved interactive playback and verified remote connectors. Consult [FEATURE_PARITY.md](FEATURE_PARITY.md) and discuss interface changes before starting a large redesign.
- Never use real customer files or credentials as test fixtures. For vulnerabilities see the [security policy](SECURITY.md).

## Developer setup

Requirements: macOS with Xcode and an iOS simulator, Git, Python 3 and XcodeGen. The declared deployment target is iOS 17.0; the latest verified CI used a newer iOS simulator. Swift source and XCTest are compiled in Xcode, not on Linux. The upstream engine is optional for offline development.

1. Fork the community repository on GitHub. If it is still private, request authorized access.
2. Clone your fork, add the original as upstream and create a topic branch. Replace `YOUR-USERNAME`, `OWNER`, and `REPOSITORY` with the appropriate GitHub names:

```sh
git clone https://github.com/YOUR-USERNAME/REPOSITORY.git OpenTVStudio-Mobile
cd OpenTVStudio-Mobile
git remote add upstream https://github.com/OWNER/REPOSITORY.git
git switch -c fix/short-description
```

3. Develop from the tracked `App/`, `Tests/`, `scripts/` and `project.yml` in the repository root. They are the reviewable source files:

```sh
python3 scripts/check_source.py
brew install xcodegen
xcodegen generate
open OpenTVStudio.xcodeproj
```

Select the OpenTVStudio scheme and an available iPhone/iPad simulator. No API key is required for the local workspace. To test a physical device, configure your own Apple development team and signing in Xcode; never commit certificates or provisioning profiles. See the [in-app guide](README.md#in-app-setup-and-user-guide) for a sample offline project and service setup.

## Source map

| Path in the source project | Responsibility |
| --- | --- |
| App/Core | Project state, canvas port validation, graph and story logic |
| App/Media | AVFoundation export, Core Image effects, static GLB and SceneKit rendering |
| App/Networking | Authenticated API, engine, direct provider, remote agents, MCP and ComfyUI clients |
| App/UI | Native SwiftUI editors, views, navigation and settings |
| App/Resources | Bundled workflow templates and skill documents |
| Tests | XCTest unit and synthetic integration coverage |
| scripts/check_source.py | Source structure and bundled resource checks |
| project.yml | XcodeGen targets, dependencies, minimum platform |

## Quality and security expectations

- Keep changes focused; match surrounding Swift formatting and naming. Avoid unrelated reformatting, new dependencies without justification, and WebView rewrites of native views.
- Preserve backwards compatibility of saved projects; add decoding/migration tests for schema changes. Never silently delete user assets.
- Keep local features usable with no credentials. Maintain HTTPS, Keychain and explicit confirmation boundaries for remote uploads, tool calls and paid generation. Do not add a provider token or public unauthenticated server to code.
- Include accessibility, compact iPhone layout, iPad behavior, cancellation and failure states where relevant. Keep time-consuming operations off the main thread.
- Add regression tests for changed logic. A screenshot alone is not proof of a working feature. Mark physical-device, live-provider and GPU tests honestly when not performed.

## Test before opening a pull request

From the source project directory:

```sh
python3 scripts/check_source.py
xcodegen generate
xcrun simctl list devices available
xcodebuild test -scheme OpenTVStudio \
  -destination 'platform=iOS Simulator,id=REPLACE_WITH_SIMULATOR_UDID' \
  CODE_SIGNING_ALLOWED=NO
xcodebuild build -scheme OpenTVStudio -configuration Release \
  -sdk iphoneos -destination generic/platform=iOS \
  CODE_SIGNING_ALLOWED=NO CODE_SIGNING_REQUIRED=NO
```

Replace the placeholder with a real simulator UDID. For UI work, include redacted simulator screenshots and reproduction steps. For media work, use generated or licensed fixtures and verify output size, duration and playback. For remote clients, use mock responses where possible and test timeout, authorization, malformed data and cancellation paths. Use your own configured test server only for live integration.

## Submit a contribution

For normal contributions, edit and commit the tracked Swift, test and configuration files directly. Do not add archive snapshots or generated copies of source files. Do not include build output, .env files, credentials, private projects or generated media. Each change must be visible in the Git diff.

1. Commit the narrow change and relevant tests/docs; use an informative commit subject such as `fix: preserve timeline clips on reload`.
2. Push your topic branch to your own fork and open a pull request against the original repository's main branch. Link the issue, explain the change and post test results and screenshots when useful.
3. Address review comments. The maintainer reviews code, test evidence, licensing and security. Passing CI is necessary but not proof that every feature works on physical devices. A maintainer decides whether to merge; there is no automatic approval for external code.

A public repo allows anyone to fork and propose contributions; it does not give direct write access to the maintained branch. Keep pull request CI read-only and do not expose signing or API secrets to untrusted jobs.

## License and attribution

The project is licensed under [Apache-2.0](LICENSE). Retain copyright and attribution notices from [NOTICE](NOTICE), respect compatible third-party licenses and document new source or asset provenance. Submit only material you have the right to contribute under the project license. Do not include proprietary desktop binaries or credentials.

## Bahasa Indonesia

Semua orang boleh mengusulkan fitur, melaporkan bug, memperbaiki dokumentasi, menguji perangkat, atau mengirim Pull Request. Gunakan fork dan branch sendiri, jalankan pengujian, sertakan bukti hasil, dan tunggu review maintainer. Dilarang mengunggah token, API key, sertifikat, atau data proyek pribadi. Kontribusi tidak memerlukan layanan AI berbayar.
