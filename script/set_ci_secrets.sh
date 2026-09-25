#!/usr/bin/env bash
# Gives the release workflow what it needs to sign and notarize, as GitHub Actions secrets on flemking/branchspace.
# Run it yourself, once: the sensitive values go straight from your keychain and ~/.branchspace-signing to GitHub
# and are never printed. macOS may ask once to let `security` read the .p12 password from your keychain.
#   script/set_ci_secrets.sh
set -euo pipefail

REPO="flemking/branchspace"
IDENTITY="Developer ID Application: Babatounde Bohiki (A3LPUVNR8D)"
P12="$HOME/.branchspace-signing/DeveloperID.p12"
[ -f "$P12" ] || { echo "error: no $P12 — the Developer ID export is missing" >&2; exit 1; }

gh secret set APPLE_DEVELOPER_ID_APPLICATION -R "$REPO" --body "$IDENTITY"
gh secret set APPLE_ID -R "$REPO" --body "jb@webxify.com"
gh secret set APPLE_TEAM_ID -R "$REPO" --body "A3LPUVNR8D"
base64 -i "$P12" | gh secret set APPLE_CERTIFICATE_P12_BASE64 -R "$REPO"
security find-generic-password -a branchspace -s "BranchSpace Developer ID p12" -w | gh secret set APPLE_CERTIFICATE_PASSWORD -R "$REPO"
# The workflow creates a throwaway keychain on the runner; this is its password, used nowhere else.
openssl rand -base64 24 | gh secret set KEYCHAIN_PASSWORD -R "$REPO"

echo
echo "Last one: paste the app-specific password you use for notarytool (account.apple.com → App-Specific Passwords)."
echo "Nothing shows while you paste. If you no longer have it, create a new one there first."
gh secret set APPLE_APP_PASSWORD -R "$REPO"

echo
gh secret list -R "$REPO"
