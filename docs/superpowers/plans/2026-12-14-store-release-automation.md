# Store Release Automation (repo-infra) Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** A TemperAare release is two clicks in GitHub: dispatch *Create release PR*, then merge the pull request. Merging puts the new version live on Google Play (production, 100 %) and submits it to App Store review with automatic release on approval. The "What's new" text comes from CHANGES.md in English, German and French.

**Architecture:** The repository joins the repo-infra v2 standard (`oposs/repo-infra`, release flow D28) with changelog fragments (D40, directory `CHANGES.d/`). repo-infra has no Flutter, Play or App Store piece, so the mobile work lives in project-owned workflows:
- `ci-local.yml` runs analyze, tests and the fragment translation check.
- `release-build-local.yml` builds the signed `.aab` and `.ipa` and the per-language store notes *before* the merge, and attaches them to the draft release.
- `publish-stores-local.yml` hands those exact files to the stores *after* the merge, before `finalize` makes the GitHub release public.

The store side uses fastlane (`supply` for Play; `deliver` for the App Store upload, the wait for build processing, the notes and the review submission). The build logic and the notes tool live under `tool/release/`, so every step can be run and proven on the Mac before it runs in CI.

**Tech Stack:** GitHub Actions, repo-infra v2 pieces at `@v2`, Flutter 3.50.3, Dart (notes tool), `xcodebuild` with an App Store Connect API key (automatic cloud signing), fastlane through Bundler (`Gemfile` + `Gemfile.lock`).

**Spec:** No separate spec. The decisions are listed under "Decisions" below. The standard this plan follows is the repo-infra skill (`skills/repo-infra/references/onboarding.md`, `release-flow.md`, `conventions.md` "Changelog fragments (D40)", `catalogue.md` in `oposs/repo-infra` at v2.21.0).

## Decisions

Decisions 2, 3 and 10 were settled by the user on 2026-12-14. The rest are recommended by Claude and still need the user's confirmation.

1. **Project-owned workflows now, a new repo-infra piece later.** No piece fits (teaching-the-standard stage 1). Prove the mobile release here first. Once it has shipped one release, propose `ri-ci-flutter`, `ri-release-flutter-mobile` and `ri-publish-app-stores` upstream.
2. **Fully automatic (user, 2026-12-14).** Play: track `production`, rollout 100 %. A staged rollout would need a manual raise later, so it does not fit. App Store: upload, wait for processing, set the notes, submit for review, release automatically on approval. TestFlight and the Play internal testers get the same build along the way.
3. **Store notes from CHANGES.md for all languages (user, 2026-12-14).** The repository switches to changelog fragments (`CHANGES.d/`). Each entry is written in English and carries `de:` and `fr:` sub-bullets (format below).
4. **Build number** = `major*10000 + minor*100 + patch` (1.9.0 → 10900), passed to Flutter as `--build-number`. It is above today's 17 and rises with every release on both stores. Minor and patch must stay below 100.
5. **Version source:** `pubspec.yaml` reads `version: X.Y.Z`, with no `+N`. It is the only entry in `version_files`.
6. **Start version:** an annotated base tag `v1.8.0` on the onboarding merge commit (1.8.0+17 is in the stores). The first release, dispatched as `feature`, becomes 1.9.0.
7. **Default branch** `master` → `main` (D1, settled by the standard). The user renames it in GitHub Settings.
8. **iOS signing:** the App Store Connect API key with the **Admin** role, Xcode automatic signing with `-allowProvisioningUpdates`, and a cloud-managed Apple Distribution certificate. Apple's forum reports App Manager keys failing at cloud signing. Fallback if Admin also fails: export the Apple Distribution `.p12` and the profile as secrets. That fallback is not planned in detail here.
9. **fastlane for the store side.** Submitting for review needs several App Store Connect API calls: create the version, wait for processing, attach the build, set the localized notes, submit. `deliver` does all of that, and `supply` does the Play side with per-locale changelogs. That is less code than our own API client. fastlane runs through Bundler with a committed `Gemfile.lock`. The build stays plain `flutter`/`xcodebuild`, so fastlane touches nothing but the stores.
10. **Notes format (user, 2026-12-14).** It stays inside the D40 rules: a fragment body holds only `- ` entries and continuation lines indented by two spaces.

    ```
    - Charts load faster when zooming out to a year.
      - de: Diagramme laden beim Herauszoomen auf ein Jahr schneller.
      - fr: Les graphiques se chargent plus vite en vue annuelle.
    ```

    The English line is the entry. The `de:`/`fr:` sub-bullets are its translations. CHANGES.md and the GitHub release show all three, as a nested list.
11. **Export compliance:** `ITSAppUsesNonExemptEncryption` = `false` in `ios/Runner/Info.plist`. The app uses only HTTPS (exempt), and without the key App Store Connect stops each build at the compliance question, which would block the automatic submission.
12. **Notes follow the listings (user, 2026-12-14).** The publish step reads the languages each store listing has and sends English to `en-*`, German to `de-*`, French to `fr-*`. A listing language with no translation gets English. No locale list in the repository. If the listings are English only, only English goes out. The app's own languages (de/en/fr from `lib/l10n`) are independent of the listings.

## Global Constraints

- Every repo-infra piece is called as `oposs/repo-infra/.github/workflows/<piece>.yml@v2`. No piece is copied or edited in the repository.
- Project-owned workflows:
  - trigger on `workflow_call` only;
  - set `timeout-minutes` on every job;
  - check out `ref: ${{ inputs.ref }}` (publish: `needs.publish.outputs.head`);
  - ask for no more than `contents: read`;
  - put conditions in steps, never on jobs.
- Release artifacts are uploaded as `release-asset-*`. `release_assets` lists `temperaare-*.aab`, `temperaare-*.ipa`, `whatsnew-*.txt`.
- Fragments: `CHANGES.d/{new,changed,fixed}/<YYYYMMDD-HHMM>-<4 hex>-<topic>.md` (name regex in conventions.md D40). Every entry carries exactly one `de:` and one `fr:` sub-bullet.
- Store text limits: Play 500 characters per language, App Store 4000. The release build fails above them.
- Secrets (GitHub repository secrets, set by the user with `gh secret set`; never pasted into chat, never written to the repo):
  `ANDROID_UPLOAD_KEYSTORE` (base64 of `~/.keystore/upload-temperaare.jks`), `ANDROID_KEYSTORE_PASSWORD`, `ANDROID_KEY_ALIAS`, `ANDROID_KEY_PASSWORD`, `PLAY_SERVICE_ACCOUNT_JSON`, `ASC_KEY_P8`, `ASC_KEY_ID`, `ASC_ISSUER`.
- IDs: Android `ch.oetiker.temp_aar_ature`, iOS `ch.oetiker.temperaare`, team `3DUQV7Q897`.
- Flutter in CI is pinned to `3.50.3` (`subosito/flutter-action@v2`, `channel: stable`), matching the local SDK.
- Android `targetSdk` and `compileSdk` are 36. Play has refused updates below API 36 since 2026-08-31.
- No commit without the user's go-ahead for that batch (handoff §5). The admin items of the standard are confirmed one by one.

## Review Focus

1. **A missing or empty secret** must fail the build step loudly ("ANDROID_UPLOAD_KEYSTORE is empty"). Otherwise Gradle falls back to debug signing or silently produces an unsigned file. Owner: Task 3, `require_env` and its test.
2. **A fragment without a translation, or notes over a store limit**, must fail the pull request that adds it, not the release after the merge. Owner: Task 2, `--check` mode and its tests.
3. **A re-run of a failed publish** after one store already took the build must finish the release, not fail on "version code already used" or "build already uploaded". Owner: Task 5, proven by a second run.
4. **App Store review rejection** after the GitHub release is public is expected and not a workflow failure. The job ends green once the build is *submitted*. Owner: Task 5; the README says where to look.
5. **Edge-to-edge on Android 15+:** with targetSdk 36 the app draws under the status and navigation bars. Titles, tab bar and chart must stay clear of them. Owner: Task 1, emulator check.
6. **The network-dependent repository test** (handoff §4) must not make CI flaky or block a release. Owner: Task 2.

---

### Task 0: Prerequisites (user, with Claude guiding)

No code. Each item is outward-facing; do them in this order.

- [ ] Update and enable the repo-infra plugin. The cache holds 2.16.1 and the skill is not loaded in this project: `/plugin marketplace update oposs-plugins`, enable `repo-infra`. Check with `/repo-infra:check`.
- [ ] Create the App Store Connect API key: Users and Access → Integrations → Team Keys, role **Admin**. Store the `.p8` under `~/.appstoreconnect/private_keys/`. Note the key ID and the issuer ID.
- [ ] Grant the Play service account **Release to production** as well. *Release to testing tracks* was granted on 2026-12-14.
- [ ] Rename the default branch `master` → `main` in GitHub Settings → General. Then run locally: `git branch -m master main && git fetch origin && git branch -u origin/main main && git remote set-head origin -a`.
- [ ] Set the secrets (user runs; Claude supplies the commands with file paths only), e.g. `base64 -i ~/.keystore/upload-temperaare.jks | gh secret set ANDROID_UPLOAD_KEYSTORE`.

### Task 1: Android API 36, iOS export compliance and languages, version format

**Files:**
- Modify: `android/app/build.gradle` (`compileSdkVersion 35` → 36, `targetSdkVersion 34` → 36)
- Modify: `ios/Runner/Info.plist` (add `ITSAppUsesNonExemptEncryption` `<false/>`, and `CFBundleLocalizations` = `en`, `de`, `fr`, matching `lib/l10n/app_*.arb`)
- Modify: `pubspec.yaml` (`version: 1.8.0+17` → `version: 1.8.0`)

- [ ] **Step 1:** Make the edits. Run `flutter build appbundle --release --build-number=10800`. Expected: success. The manifest shows `targetSdkVersion=36` and `versionCode=10800`.
- [ ] **Step 2:** Run on an Android 16 emulator (`flutter run --release`). Check all three tabs, portrait and landscape: the titles, the tab bar and the chart labels sit clear of the status and gesture bars. Fix overlaps with `SafeArea` / `MediaQuery.paddingOf`, then check again.
- [ ] **Step 3:** `flutter analyze` (clean), `flutter test` (76 passing).
- [ ] **Step 4:** Check iOS: on the simulator, set the language to German, check the app shows German, and check iOS Settings → TemperAare offers a language choice listing English, Deutsch and Français.
- [ ] **Step 5:** Commit: `Target Android API 36; iOS export compliance and languages; version without build number`.

### Task 2: Store notes tool and offline CI

**Files:**
- Create: `tool/release/whatsnew.dart` (library plus `main`)
- Create: `test/tool/whatsnew_test.dart`
- Modify: `test/repositories/temperature_repository_impl_test.dart` (tag the live-API tests `network`)
- Create: `dart_test.yaml` (declare tag `network`)
- Create: `.github/workflows/ci-local.yml`

**Interfaces:**
- Produces, in `tool/release/whatsnew.dart`:
  - `class NotesEntry { final String en; final String de; final String fr; }`
  - `List<NotesEntry> parseEntries(String markdown)`: reads `- ` entries with `  - de:` / `  - fr:` sub-bullets. It accepts a fragment body and a `## X.Y.Z` section of CHANGES.md (`### New/Changed/Fixed` headings are skipped). It throws `FormatException` naming the entry when a translation is missing or doubled.
  - `String sectionFor(String changesMd, String version)`: the body of `## <version> - <date>`. It throws when the section is absent.
  - `Map<String, String> notesByLanguage(List<NotesEntry> entries)`: `{'en': ..., 'de': ..., 'fr': ...}`, each `• `-prefixed lines in file order.
  - CLI `dart run tool/release/whatsnew.dart --check CHANGES.d` validates every fragment and the 500-character Play limit of the notes they would produce together.
  - CLI `dart run tool/release/whatsnew.dart --build CHANGES.md <version> <outdir>` writes `<outdir>/whatsnew-<lang>.txt` for en/de/fr and fails over 500 characters.
- Produces `ci-local.yml`: `on: workflow_call`, input `ref` (string, default `''`). Job `flutter`: checkout at `ref`, flutter 3.50.3, `flutter pub get`, `flutter analyze`, `flutter test --exclude-tags network`, `dart run tool/release/whatsnew.dart --check CHANGES.d`. `timeout-minutes: 20`, `contents: read`.

- [ ] **Step 1: Write the failing tests** in `test/tool/whatsnew_test.dart`:
  - The Decision 10 example parses to one entry with the three exact strings.
  - A continuation line of the English text (indented by two spaces, not `- `) is joined to `en` with one space.
  - An entry without `fr:` → `FormatException` whose message contains the entry's English text.
  - An entry with two `de:` → `FormatException`.
  - `sectionFor` on a CHANGES.md with `## 1.9.0 - 2026-12-20` and `## 1.8.0 - …` returns only the 1.9.0 body. `sectionFor(..., '2.0.0')` throws.
  - `notesByLanguage` for two entries gives `de` == `• A-de\n• B-de`.
  - Over-limit: 30 entries of 20 characters → the `--build` path returns an error naming the language and the length.
- [ ] **Step 2:** `flutter test test/tool/whatsnew_test.dart` → fails (no library).
- [ ] **Step 3:** Implement `whatsnew.dart`.
- [ ] **Step 4:** `flutter test test/tool/whatsnew_test.dart` → pass.
- [ ] **Step 5:** Tag the live-API tests `network`. Expected: `flutter test --exclude-tags network` passes with Wi-Fi off.
- [ ] **Step 6:** Write `ci-local.yml`.
- [ ] **Step 7:** Commit: `Store notes from changelog fragments; offline CI`.

### Task 3: Release build scripts, proven on the Mac

**Files:**
- Create: `tool/release/lib.sh`: `require_env NAME...` (exits 1 naming the first unset or empty variable) and `build_number VERSION` (Decision 4; rejects a minor or patch ≥ 100 and anything that is not `X.Y.Z`).
- Create: `tool/release/test_lib.sh`: plain bash assertions.
- Create: `tool/release/build-android.sh VERSION OUTDIR`:
  - needs `ANDROID_UPLOAD_KEYSTORE` (base64), `ANDROID_KEYSTORE_PASSWORD`, `ANDROID_KEY_ALIAS`, `ANDROID_KEY_PASSWORD`;
  - writes the keystore and a `key.properties` into a `mktemp -d` directory, removed on exit (trap);
  - points Gradle at it with `ANDROID_KEY_PROPERTIES`;
  - runs `flutter build appbundle --release --build-name=VERSION --build-number=$(build_number VERSION)`;
  - writes `OUTDIR/temperaare-VERSION.aab`.
- Modify: `android/app/build.gradle`: read the `key.properties` path from env `ANDROID_KEY_PROPERTIES` when set, else `../key.properties` as today.
- Create: `tool/release/build-ios.sh VERSION OUTDIR`:
  - needs `ASC_KEY_P8` (key file contents), `ASC_KEY_ID`, `ASC_ISSUER`; writes the key to a temp file (trap-removed);
  - runs `flutter build ios --release --no-codesign --build-name … --build-number …`;
  - runs `xcodebuild archive -workspace ios/Runner.xcworkspace -scheme Runner -configuration Release -archivePath … -allowProvisioningUpdates -authenticationKeyPath … -authenticationKeyID … -authenticationKeyIssuerID …`;
  - runs `-exportArchive` with `tool/release/ExportOptions.plist`;
  - writes `OUTDIR/temperaare-VERSION.ipa`.
- Create: `tool/release/ExportOptions.plist`: `method` `app-store-connect`, `destination` `export`, `signingStyle` `automatic`, `teamID` `3DUQV7Q897`.

- [ ] **Step 1: Write the failing tests** in `test_lib.sh`:
  - `build_number 1.9.0` → `10900`; `build_number 2.0.13` → `20013`;
  - `build_number 1.100.0` → exit ≠ 0; `build_number 1.9` → exit ≠ 0;
  - `FOO= require_env FOO` → exit ≠ 0 with `FOO` in stderr; `FOO=x require_env FOO` → exit 0.
- [ ] **Step 2:** `bash tool/release/test_lib.sh` → fails (lib missing).
- [ ] **Step 3:** Implement `lib.sh`.
- [ ] **Step 4:** `bash tool/release/test_lib.sh` → all pass.
- [ ] **Step 5:** Write the Android script and the Gradle change. Proof (the user exports the env vars from their own files): `tool/release/build-android.sh 1.8.1 /tmp/out`. Expected:
  - `temperaare-1.8.1.aab` exists;
  - `jarsigner -verify -certs` shows the upload certificate (same SHA-256 as `upload_certificate.pem`);
  - versionCode is 10801;
  - with `ANDROID_KEY_PASSWORD` unset, the script fails naming it.
- [ ] **Step 6:** Write the iOS script and the plist. Proof: `tool/release/build-ios.sh 1.8.1 /tmp/out` with the Admin key. Expected:
  - `temperaare-1.8.1.ipa` exists;
  - `codesign -dvv` on the unzipped `.app` shows `Apple Distribution: … (3DUQV7Q897)`;
  - `CFBundleVersion` is 10801.

  On a cloud-signing 403: stop and take Decision 8's fallback to the user.
- [ ] **Step 7:** Commit: `Release build scripts for Android and iOS`.

### Task 4: repo-infra callers, config, CHANGES.md in fragment mode

**Files:**
- Create: `.github/workflows/ci.yml`: modelled on `references/examples/mtuspy/ci.yml`.
  - Jobs: `flutter` (calls `./.github/workflows/ci-local.yml` with `ref`), `release-pr-current`, `release-verdict`, `ci-passed`.
  - `ci-passed` is copied word for word from `assets/callers/ci-passed.yml`, with `needs: [flutter, release-pr-current, release-verdict]`.
  - `flutter` and `release-pr-current` carry the D31 `if:`.
- Create: `.github/workflows/changelog.yml`, `.github/workflows/release-pr.yml`: word for word from `assets/callers/`. `release-pr.yml` already passes `secrets: inherit` to `release-build.yml`.
- Create: `.github/workflows/release-build.yml`: one job `local` calling `./.github/workflows/release-build-local.yml` with `version`, `ref`, `secrets: inherit`.
- Create: `.github/workflows/release-build-local.yml`, inputs `version` and `ref`. Secrets go in through the `env:` of the build step only.
  - Job `android` (`ubuntu-latest`, Java 17, flutter 3.50.3, timeout 30): `build-android.sh`; artifact `release-asset-android`.
  - Job `ios` (`macos-latest`, flutter 3.50.3, timeout 60): `build-ios.sh`; artifact `release-asset-ios`.
  - Job `notes` (`ubuntu-latest`, timeout 10): `whatsnew.dart --build CHANGES.md $version out/`; artifact `release-asset-notes`. On the release branch CHANGES.md already holds the rolled `## X.Y.Z` section.
- Create: `.github/repo-infra.json`:
  - `moving_major_tag: false`;
  - `version_files`: one `pubspec.yaml` entry with pattern `^version:\s*[0-9]+\.[0-9]+\.[0-9]+`, replacement `version: $VERSION`, verify `^version: $VERSION$`;
  - `release_assets`: `["temperaare-*.aab", "temperaare-*.ipa", "whatsnew-*.txt"]`;
  - `exceptions`: only rules the user rules out. Expected: none, since `man-page` and `demo` do not apply.
- Create: `CHANGES.md` directly in fragment mode: a header with the note `` Changelog fragments: `CHANGES.d/` ``, no `[Unreleased]`, no released section yet.
- Create: `CHANGES.d/README.md` (how to write a fragment, with the Decision 10 example). Add the first fragments with de/fr translations: `changed/` "Targets Android 16", and `new/` for the chart changes since the last store release (c27ac78, 16b9cf5: min/max bands, combined landscape view, faster history chart). The user reviews the wording.
- Install: `repo_infra apply --item dependabot`. G7 (oposs/repo-infra#152): ask the user whether `pub` and `bundler` get entries.

- [ ] **Step 1:** Write the files.
- [ ] **Step 2:** `python3 "${CLAUDE_PLUGIN_ROOT}/skills/repo-infra/scripts/repo_infra" check`. Fix findings until it exits 0. Accept as expected only: the admin items not yet applied, and `release-publish.yml` missing until Task 5. Check that it reports fragment mode with no rule broken.
- [ ] **Step 3:** `dart run tool/release/whatsnew.dart --check CHANGES.d` passes. `actionlint .github/workflows/*.yml` is clean.
- [ ] **Step 4:** Commit: `Join the repo-infra release standard with changelog fragments`.

### Task 5: Publish to the stores after the merge

**Files:**
- Create: `Gemfile` (`gem "fastlane"`), `Gemfile.lock` (`bundle lock --add-platform x86_64-linux arm64-darwin`).
- Create: `fastlane/Fastfile`. No `Appfile` secrets; everything comes from env.
  - Lane `android publish` (env `AAB`, `VERSION_CODE`, `NOTES_DIR`, `PLAY_SERVICE_ACCOUNT_JSON`):
    1. Read the listing locales (`edits.listings.list` through supply's client). For each, write `whatsnew-<lang>.txt` for its language prefix (English when there is no such file) to `fastlane/metadata/android/<locale>/changelogs/<VERSION_CODE>.txt`.
    2. Run `upload_to_play_store(package_name: "ch.oetiker.temp_aar_ature", track: "production", aab: AAB, json_key_data: …, skip_upload_metadata: true, skip_upload_images: true, skip_upload_screenshots: true)`.
    3. If VERSION_CODE is already on the production track, log and succeed.
  - Lane `ios publish` (env `IPA`, `VERSION`, `NOTES_DIR`, `ASC_KEY_*`):
    1. Load the key with `app_store_connect_api_key`. Read the app's version localizations (Spaceship); `release_notes` maps each locale to the text for its language prefix, English when there is no such file.
    2. Run `upload_to_app_store(ipa: IPA, app_version: VERSION, submit_for_review: true, automatic_release: true, force: true, skip_screenshots: true, skip_metadata: false, release_notes: {apple locale → text}, precheck_include_in_app_purchases: false, submission_information: {add_id_info_uses_idfa: false})`.
    3. If the build is already uploaded, skip the binary (`skip_binary_upload: true`) and still submit. If the version is already in review, log and succeed.
- Create: `.github/workflows/release-publish.yml`, from `references/examples/mtuspy/release-publish.yml`:
  - `publish` (`ri-publish-tag`);
  - `stores` (`needs: [publish]`, `if: needs.publish.outputs.release_id != ''`), calling `./.github/workflows/publish-stores-local.yml` with `release_id`, `tag`, `head` and `secrets: inherit`;
  - `finalize` (`needs: [publish, stores]`, `expected: '[]'`).
- Create: `.github/workflows/publish-stores-local.yml`, inputs `release_id`, `tag`, `head`:
  - Both jobs check out `head` and download their assets from the draft by `release_id` (`gh api repos/{repo}/releases/{id}/assets`, asset URL with `Accept: application/octet-stream`). They take `contents: read`, raised to `write` only if the draft download is refused.
  - Job `play` (`ubuntu-latest`, Ruby via `ruby/setup-ruby` with `bundler-cache`, timeout 30): `.aab` + `whatsnew-*.txt`, then `bundle exec fastlane android publish`.
  - Job `appstore` (`macos-latest`, timeout 90, since processing waits are long): `.ipa` + `whatsnew-*.txt`, then `bundle exec fastlane ios publish`.

- [ ] **Step 1:** Write the files. `repo_infra check` exits 0. `actionlint` is clean.
- [ ] **Step 2:** Dry proof on the Mac with the Task 3 builds of `1.8.1`, without a review submission: run the iOS lane with `submit_for_review: false` (env switch `SUBMIT=0`). Expected: the lanes print the listing locales they found (report these to the user), the build reaches TestFlight, and the notes appear on a 1.8.1 version draft in App Store Connect, in each locale. Then delete that version draft in App Store Connect by hand (the user does it). Run the Play lane against track `internal` (env switch `TRACK=internal`). Expected: notes visible per language in the internal release.
- [ ] **Step 3:** Run both lanes a second time unchanged. Expected: both end green through the "already uploaded" branches (Review Focus 3).
- [ ] **Step 4:** Commit: `Publish releases to Play production and App Store review`.

### Task 6: README and documentation shape

**Files:**
- Modify: `README.md`:
  - CI and release badges between the title and the first paragraph (project-shape "Badges" snippet);
  - an install section with the App Store and Play Store links;
  - a current screenshot under `docs/`;
  - "App Store Release Instructions" replaced by a short "Releasing" section: how to write a fragment with de/fr, dispatch Create release PR, merge, and where to see the App Store review result.
- Modify: `CLAUDE.md`: a "Releases" paragraph naming the workflows, `tool/release/` and the fragment format; drop the stale test count "43".

- [ ] **Step 1:** Write it. Run the `writing-style` skill over README, CHANGES.md and the fragments. Then run the shape review (`/repo-infra:check`): every rule reads `met`, `excepted` or `does not apply`.
- [ ] **Step 2:** Commit: `README: badges, install links, release procedure`.

### Task 7: Land the onboarding (admin items confirmed one by one)

- [ ] **Step 1:** `repo_infra apply --item no-changelog-label` (confirm first).
- [ ] **Step 2:** Push the branch and open the PR. Leave off `no-changelog`: the PR carries fragments, and adding the note is judged by "Adding the note" in D40. Check that `changelog-updated` passes; if the gate refuses a fresh fragment-mode CHANGES.md without a prior `[Unreleased]`, open the PR with `no-changelog` at creation instead. Wait for `ci-passed` green, then merge after the user says so.
- [ ] **Step 3:** Confirm, then apply `required-checks`, `actions-open-pr`, `delete-merged-branches`.
- [ ] **Step 4:** Confirm, then `git tag -a v1.8.0 -m "TemperAare 1.8.0 (store build 17)" <merge commit> && git push origin v1.8.0`.
- [ ] **Step 5:** `repo_infra check` exits 0 on `main`.

### Task 8: First release, end to end

- [ ] **Step 1:** Dispatch *Create release PR* with `feature` (`gh workflow run release-pr.yml -f release_type=feature`). Expected:
  - the PR `release/v1.9.0`;
  - the `## 1.9.0` section with nested de/fr bullets;
  - a draft release with `temperaare-1.9.0.aab`, `temperaare-1.9.0.ipa` and three `whatsnew-*.txt`.
- [ ] **Step 2:** Read the CHANGES.md diff and the three notes files. Merge after the user says so.
- [ ] **Step 3:** Watch `Publish release (automatic)`. Expected:
  - tag `v1.9.0`;
  - `play` green, with 1.9.0 (10900) in production at 100 % and the German note visible in the de listing;
  - `appstore` green, with 1.9.0 "Waiting for Review" and automatic release set;
  - the GitHub release public without `release-build.json`.
- [ ] **Step 4:** Save what the proof taught to the handoff store's `_memory/` (e.g. a `flutter-mobile-release` entry). Then ask the user whether to start the upstream proposal (Decision 1).
