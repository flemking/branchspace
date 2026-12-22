# Going live with BranchSpace Pro

> Superseded in December 2026: BranchSpace is free and open source, and Pro is no longer sold. Kept for the signing notes.

Today BranchSpace ships in **early access**: the store IDs in `Info.plist` are 0, so every Pro feature is unlocked and
the site says "every feature is free until Pro launches". Installed copies update themselves (Sparkle), so everyone
receives the Free/Pro release automatically when it ships.

## 1. Lemon Squeezy (you)

1. Create the store and finish identity and payout verification.
2. **Products → New product:** "BranchSpace Pro", **single payment, $7.99**.
3. Turn on **License keys** for the product: activation limit **1** (one purchase, one Mac; move it with Deactivate), no expiry.
4. Note down:
   - **Store ID** — Settings → Stores (a number)
   - **Product ID** — the product's page URL or API (a number)
   - **Checkout URL** — product → Share → checkout link (`https://….lemonsqueezy.com/buy/…`)
5. Optional: set the purchase receipt's button to `https://branchspace.flemking.com/download/BranchSpace.dmg`.

The app never needs your Lemon Squeezy API key: activation uses the public License API with the buyer's key.

## 2. Flip the switch (Claude, once you send the three values)

- `apps/macos/BranchSpaceApp/Info.plist`: `BSLemonSqueezyStoreID`, `BSLemonSqueezyProductID`, `BSCheckoutURL`.
- `landing/src/app/content/site.ts`: `checkoutURL` — the site switches from "Coming soon" to Buy everywhere.
- Version **1.0.0**: bump `CFBundleShortVersionString`, add `## 1.0.0` to `CHANGELOG.md`, tag `v1.0.0`.
- Deploy: `gh release download v1.0.0 -p "BranchSpace.dmg"` then `script/deploy_site.sh BranchSpace.dmg`.

Buy a license yourself with a 100% discount code to test activation end to end before announcing.

## 3. Apple Developer ID (you, then automatic)

1. Join the Apple Developer Program ($99/year).
2. Create a **Developer ID Application** certificate (Xcode → Settings → Accounts → Manage Certificates → + ).
3. Export it from Keychain Access as a `.p12` with a password.
4. Create an app-specific password at account.apple.com → Sign-In and Security.
5. Run `script/set_ci_secrets.sh` — it sets all of these from your keychain and `~/.branchspace-signing`, asking only
   for the app-specific password. Or add them by hand (Settings → Secrets and variables → Actions):

| Secret | Value |
|---|---|
| `APPLE_CERTIFICATE_P12_BASE64` | `base64 -i DeveloperID.p12 \| pbcopy` |
| `APPLE_CERTIFICATE_PASSWORD` | the .p12 password |
| `KEYCHAIN_PASSWORD` | any new random string |
| `APPLE_DEVELOPER_ID_APPLICATION` | `Developer ID Application: Your Name (TEAMID)` |
| `APPLE_ID` | your Apple ID email |
| `APPLE_TEAM_ID` | the 10-character team ID |
| `APPLE_APP_PASSWORD` | the app-specific password |

The next tagged release is signed, notarized and stapled; the "Open Anyway" notes disappear from the release notes.
Then remove the first-launch note from the site (`installNote` in `landing/src/app/content/home.ts`) and its FAQ entry.

## 4. Back up the update signing key — important

Sparkle updates are signed with an EdDSA private key stored in your **login Keychain** (account `branchspace`).
If it's lost, installed copies can never be updated again. Export it once and keep it in your password manager:

```sh
.build/artifacts/sparkle/Sparkle/bin/generate_keys --account branchspace -x ~/Desktop/branchspace-sparkle-key.txt
```

Store the file's contents somewhere safe, then delete the file. The public half is `SUPublicEDKey` in `Info.plist`.

## Releasing, every time

Releases are built on this Mac — free, since Developer ID signing and notarization need no CI (macOS Actions
minutes cost 10x and ran out on the free plan).

1. Bump `CFBundleShortVersionString`; add a `## <version>` section to `CHANGELOG.md` (it becomes the release notes in
   GitHub and in the in-app update window). Commit.
2. `script/release.sh <version>` — tests, builds a universal DMG signed with the Developer ID, notarizes and staples
   it, tags and pushes, deploys the site with the DMG and the signed `appcast.xml`, and creates the GitHub release.
   Nothing is published unless notarization succeeds. The build number is the commit count, so it always increases.

The `Release macOS app` and macOS `CI` workflows still exist but only run when started by hand in the Actions tab.
