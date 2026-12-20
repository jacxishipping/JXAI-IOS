# run.cloud IPA build

These files build a signed `JXAI IOS` IPA on run.cloud without a Mac:

- `.github/workflows/build-ipa.yml` runs the build on GitHub Actions (manual dispatch or a `v*` tag) with the run.cloud CLI and uploads `build/JXAI-IOS.ipa` as a workflow artifact.
- `.runcloud/build-ipa.sh` is the build step itself: it writes the signing material to a temporary directory, then runs `runcloud xcode build` with a device SDK, Release configuration, your distribution certificate, and your provisioning profile, and downloads the signed IPA.

## One-time setup

1. In the app target’s Signing & Capabilities, set the real bundle identifier (it is still the template placeholder `com.organizationName.JXAI-IOS`) and make sure it matches the App ID in your provisioning profile.
2. Create an API key in the run.cloud dashboard and add these GitHub repository secrets (Settings → Secrets and variables → Actions):

   | Secret | Value |
   | --- | --- |
   | `RUN_CLOUD_API_KEY` | Your run.cloud API key |
   | `SIGNING_P12_BASE64` | `base64 -i Distribution.p12` for your Apple Distribution certificate and private key |
   | `SIGNING_P12_PASSWORD` | The password you set when exporting the `.p12` |
   | `PROVISIONING_PROFILE_BASE64` | `base64 -i JXAI\ IOS.mobileprovision` for the App Store profile that matches the bundle identifier |

3. Optional repository variable `APPLICATION_ID`: set it to your app’s bundle identifier so run.cloud can reuse the built artifact as an Asset across builds.

## Run the build

- In GitHub: Actions → **Build IPA** → Run workflow, or push a tag such as `v1.0.0`.
- Locally, with the same variables exported and the `runcloud` CLI signed in or given `RUN_CLOUD_API_KEY`:

  ```sh
  bash .runcloud/build-ipa.sh
  ```

run.cloud never takes an App Store Connect API key; upload the downloaded IPA to TestFlight with Transporter or `xcrun altool --upload-app` from your own pipeline.
