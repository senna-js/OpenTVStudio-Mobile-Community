# Public release checklist

This clean repository contains the native application source and community documentation, without the private repository’s commit history, issue history, screenshots, historical ZIP, GitHub App installation configuration, or secrets.

## Before publishing

- Create a separate empty repository, initially private, and import only this source tree. Do not mirror or fork a private repository. Check that your Git commit email is your GitHub-provided noreply address before committing.
- In Settings → Actions → General, use read-only default workflow permissions. Do not provide repository secrets to workflows from untrusted forks.
- Run **Build native unsigned IPA**, **Public readiness audit**, and optionally **Capture native simulator screenshots**. Inspect the resulting logs and synthetic screenshot artifacts privately before sharing them. A heuristic secret scan does not prove the absence of all secrets or personal information.
- Configure protection for `main`: pull requests, at least one review for external contributions, current passing `build` check, resolved conversations, and no force pushes or deletion. Keep an emergency maintainer bypass only if required for a solo maintainer.
- Verify LICENSE, NOTICE, UPSTREAM.txt, README and contributor instructions remain accurate.
- Once the owner has reviewed the exact files, artifacts, visibility consequences, and repository name, the owner can make the separate repository public. Keep all private code history and gallery assets in the original private repo.

## Optional automated advisory review

The public copy deliberately does not include any installation-specific bot IDs, private keys, repository IDs, or secret configuration. If a maintainer chooses to configure an advisory GitHub App for this new repository, grant only the minimum necessary permissions, keep private keys in GitHub Secrets, use trusted base-branch workflow code, and never run user-contributed code in a secret-bearing job. Never automatically merge or approve external contributions.
