# Security policy

## Supported versions

The project is in alpha. The current 0.1.x line receives best-effort security fixes; no long-term support or response-time guarantee is offered.

## Report a vulnerability privately

Use the repository's Security / Advisories private vulnerability reporting feature if available. Do not publish a proof of concept, access token, personal media or exploit details in a public issue. If private reporting is not available, open a minimal issue requesting a secure contact channel without revealing any sensitive details. Include privately the affected version/commit, component, reproduction steps using synthetic data, impact and proposed mitigation if known. Allow maintainers time to investigate and coordinate disclosure.

Only test systems and accounts you own or are authorized to test. Do not test third-party servers or provider accounts. Avoid accessing real user data.

## Project security requirements

- Keep credentials in Keychain and server-side configuration; never log or commit API keys, signing material or personal project archives.
- Maintain authenticated HTTPS transport, explicit approval for remote uploads/tool actions, archive traversal and size protections, and bounded media/model inputs.
- Do not use production secrets in PR builds. Untrusted contributions must never receive signing, deployment or provider credentials.
- Treat third-party API responses, templates, skill files and MCP tool descriptions as untrusted input.

See [CONTRIBUTING.md](CONTRIBUTING.md) for review requirements.
