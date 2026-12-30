# Common build / test / e2e commands for gym_tracker.
# `just` (or `nx just`) lists recipes; `just <name>` runs one.
#
# Lessons baked in:
#  * The watch never uses Firebase; phone/web opt in with
#    --dart-define=SYNC_BACKEND=firestore.
#  * flutter always writes app-<variant>.apk, so each APK recipe copies its
#    output to a per-target name (gym-watch.apk / gym-phone.apk). Install from
#    those, not from app-debug.apk, which the next build overwrites.

# --- Host- and device-dependent knobs ----------------------------------------
# Override any of these on the command line, e.g. `just PHONE_ABIS=android-x64
# phone-apk` — no env plumbing needed.

# Release (AOT) by default. A release build needs gen_snapshot, which Flutter
# ships only for x86_64 Linux hosts; the dev container copies that binary where
# an aarch64 host looks for it and runs it through qemu. Both build types sign
# with the debug key and stay debuggable, so either installs over the other
# with its data. `just APK_MODE=--debug phone-apk` builds JIT for a host
# without that copy.
APK_MODE := "--release"

# "debug" / "release" — flutter names its output app-<variant>.apk.
APK_VARIANT := trim_start_match(APK_MODE, "--")
APK_OUT := "build/app/outputs/flutter-apk"

# Target-device ABIs. The watch APK is fat (32 + 64) because plenty of shipping
# Wear OS watches are 32-bit armeabi-v7a while Wear emulators are arm64 — an
# arm64-only APK installs on such a watch and then crashes at launch with a
# missing libflutter.so.
WATCH_ABIS := "android-arm,android-arm64"
PHONE_ABIS := "android-arm64"
UPLOAD_PROPERTIES := "/cache/android/gym-tracker-upload/upload.properties"

# Whether the build seeds the starter exercise library on a first launch into an
# empty library. Override for a device being reinstalled into an account that
# already has one — `just SEED_STARTER=false phone-apk` — because seeding then
# signing in duplicates the whole library on the server (the seed mints fresh
# uuids and the sign-in push writes them as new documents). Sync repopulates the
# library instead.
SEED_STARTER := "true"

# adb serials for the e2e recipes. No default in the repo — a serial is a
# property of your local emulators/devices. Set them in the environment, or
# pass one explicitly: `just e2e <serial>`.
PHONE_DEVICE := env_var_or_default("GYM_PHONE_DEVICE", "")
WEAR_DEVICE := env_var_or_default("GYM_WEAR_DEVICE", "")

# Android package name (android/app/build.gradle.kts) and the prod Firebase
# project (.firebaserc). Both are needed by the backup recipes, which address
# app-private paths on the device.
APP_ID := "com.otin.gym_tracker"
FIREBASE_PROJECT := "gym-tracker-44a5f"

# Stamped into every build and shown at the bottom of the account screen, so
# "is the browser running the bundle I just deployed?" is answerable by looking
# rather than by hashing main.dart.js. `-dirty` means the tree had uncommitted
# changes, i.e. the build does not correspond to any commit. No spaces: it is
# passed through --dart-define.
BUILD_ID := `printf '%s%s-%s' "$(git rev-parse --short HEAD 2>/dev/null || echo nogit)" "$(git diff --quiet HEAD 2>/dev/null || echo -dirty)" "$(date +%Y%m%d-%H%M)"`
BUILD_DEFINE := "--dart-define=BUILD_ID=" + BUILD_ID

# Where the web app's consent page sends an assistant's answer. Baked into the
# bundle, so a crafted link can't point the user's ID token elsewhere. Empty
# disables the page.
MCP_SERVER_URL := env_var_or_default("MCP_SERVER_URL", "")
MCP_DEFINE := "--dart-define=MCP_SERVER_URL=" + MCP_SERVER_URL

# List recipes
default:
    @just --list

# Static analysis
analyze:
    flutter analyze

# Unit + widget test suite. --no-pub skips the (slow) implicit `pub get` on every
# run; run `flutter pub get` yourself after changing dependencies.
[doc('Unit + widget test suite')]
test:
    flutter test --no-pub

# The subset that can run in a real browser, so `kIsWeb` branches actually
# execute. `just test` runs everything on the VM, where kIsWeb is always false:
# a web-only path is compiled but never run, and a test asserting its absence
# passes for the wrong reason. selectable_on_web_test asserts both directions
# and skips the half that doesn't apply, so it only really passes when BOTH
# recipes have run.
#
# The list is explicit because it can't be derived: anything importing
# lib/data/database.dart pulls drift -> sqlite3 -> dart:ffi, which a browser
# doesn't have, and the whole run fails to compile rather than skipping. Add a
# new test here when it has no database dependency.
[doc('Browser-side tests, so kIsWeb branches actually run')]
test-web:
    flutter test --no-pub --platform chrome \
      test/build_info_test.dart \
      test/circuit_nav_test.dart \
      test/circuit_rest_v15_test.dart \
      test/circuit_units_test.dart \
      test/health_upload_consent_test.dart \
      test/selectable_on_web_test.dart \
      test/sync_codec_test.dart \
      test/sync_payload_guard_test.dart \
      test/target_suggestion_test.dart

# A single test file, e.g. `just test-file test/database_test.dart`
test-file file:
    flutter test --no-pub {{file}}

# A single test by name, e.g. `just test-name 'circuit alternation'`
test-name name:
    flutter test --no-pub --plain-name '{{name}}'

# Every exercise that has a pose, as one PNG grid at build/figure_contact_sheet.png
# and one per group under build/figure_contact_sheets/
[doc('Render all exercise figures into contact-sheet PNGs, whole and per group')]
contact-sheet:
    flutter test --no-pub test/figure_contact_sheet_test.dart

# Drift codegen — run after editing lib/data/database.dart. --force-jit is
# mandatory: sqlite3_flutter_libs >= 3.0 ships a build hook that breaks
# `dart compile`, which build_runner uses by default.
[doc('Drift codegen (run after editing lib/data/database.dart)')]
codegen:
    flutter pub run build_runner build --force-jit

# Re-dump the drift schema history and regenerate the classes migration_test
# runs against. Mandatory after *every* schema change: without it the migration
# test still builds the old version and validates nothing new. Both output
# directories are committed — drift_schemas/ is the history, and a version never
# dumped can never be tested again.
[doc('Re-dump drift schemas + regenerate test schema classes (after a schema change)')]
schema:
    dart run drift_dev schema dump lib/data/database.dart drift_schemas/
    dart run drift_dev schema generate --data-classes --companions \
        drift_schemas/ test/drift_schemas/

# APK for the watch + Wear emulator (fat 32+64 by default). Copied to a
# per-target name because flutter always writes app-<variant>.apk — without
# the copy, building the other target overwrites this one.
[doc('APK for the watch + Wear emulator (fat 32+64)')]
watch-apk:
    flutter build apk {{APK_MODE}} --target-platform {{WATCH_ABIS}} {{BUILD_DEFINE}}
    cp {{APK_OUT}}/app-{{APK_VARIANT}}.apk {{APK_OUT}}/gym-watch.apk

# APK for the phone + Firestore backend. The Google Web client id
# (serverClientId for the native Android sign-in) is baked into the app as a
# const default, so no dart-define is needed here. Override only to target a
# different Firebase project: GOOGLE_SERVER_CLIENT_ID=... just phone-apk.
[doc('APK for the phone + Firestore backend')]
phone-apk:
    flutter build apk {{APK_MODE}} --target-platform {{PHONE_ABIS}} --dart-define=SYNC_BACKEND=firestore --dart-define=SEED_STARTER={{SEED_STARTER}} {{BUILD_DEFINE}} \
      {{ if env_var_or_default("GOOGLE_SERVER_CLIENT_ID", "") != "" { "--dart-define=GOOGLE_SERVER_CLIENT_ID=" + env_var("GOOGLE_SERVER_CLIENT_ID") } else { "" } }}
    cp {{APK_OUT}}/app-{{APK_VARIANT}}.apk {{APK_OUT}}/gym-phone.apk

# App bundle for Play, signed with the upload key (Play re-signs it with the app signing key).
# Each upload needs a higher versionCode than the last, and phone and watch
# bundles share that space. `tool/play-upload.sh --next-code` on the host gives
# the number: the phone takes it, the watch takes it plus 1.
[doc('Play app bundle for the phone, signed with the upload key; build is the versionCode from tool/play-upload.sh --next-code')]
phone-aab build: _upload-key-properties
    PLAY_UPLOAD=1 PLAY_FORM_FACTOR=phone flutter build appbundle --release --build-number {{build}} --target-platform {{PHONE_ABIS}} --dart-define=SYNC_BACKEND=firestore --dart-define=SEED_STARTER={{SEED_STARTER}} {{BUILD_DEFINE}}
    cp build/app/outputs/bundle/release/app-release.aab build/app/outputs/bundle/release/phone-release.aab

# App bundle for the Wear OS track. Phone and watch bundles share one
# versionCode space, so the watch one is the phone one plus 1.
[doc('Play app bundle for the watch, signed with the upload key; build is the phone versionCode plus 1')]
watch-aab build: _upload-key-properties
    PLAY_UPLOAD=1 flutter build appbundle --release --build-number {{build}} --target-platform {{WATCH_ABIS}} {{BUILD_DEFINE}}
    cp build/app/outputs/bundle/release/app-release.aab build/app/outputs/bundle/release/watch-release.aab

[private]
_upload-key-properties:
    @test -f {{UPLOAD_PROPERTIES}} || { echo "{{UPLOAD_PROPERTIES}} not found: the upload key folder is not mounted into this container" >&2; exit 1; }
    cp {{UPLOAD_PROPERTIES}} android/key.properties

# As phone-apk, but the app seeds demo routines on first launch (reps sets, a
# circuit pair, a time-kind hold) — the fixtures worth having when verifying a
# change by hand, without a couple of dozen taps to build them. The seed refuses
# to run unless the routine library is completely empty, so it can't overwrite
# real data; `adb shell pm clear com.otin.gym_tracker` gives you a clean slate.
[doc('APK for the phone, pre-seeded with demo routines')]
phone-apk-demo:
    flutter build apk {{APK_MODE}} --target-platform {{PHONE_ABIS}} \
      --dart-define=SYNC_BACKEND=firestore --dart-define=SEED_DEMO=true {{BUILD_DEFINE}}
    cp {{APK_OUT}}/app-{{APK_VARIANT}}.apk {{APK_OUT}}/gym-phone.apk

# A debug phone APK that signs in and syncs against the Firebase emulators of
# `just up` instead of the prod project. It dials localhost, the phone's own, so
# run phone-emulator-ports before launching it.
[doc('Debug phone APK against the Firebase emulators of just up')]
phone-apk-emulator:
    flutter build apk --debug --target-platform {{PHONE_ABIS}} \
      --dart-define=SYNC_BACKEND=firestore --dart-define=FIREBASE_USE_EMULATOR=true {{BUILD_DEFINE}}
    cp {{APK_OUT}}/app-debug.apk {{APK_OUT}}/gym-phone.apk

# Points a phone emulator's localhost:4119 and :4120 at the auth and Firestore
# emulators, so a phone-apk-emulator build reaches them. Refuses a handset, as
# e2e does.
[doc('adb reverse of the auth and Firestore emulator ports onto a phone emulator')]
phone-emulator-ports device=PHONE_DEVICE:
    #!/usr/bin/env bash
    set -uo pipefail
    test -n "{{device}}" || { echo "no device: pass an adb serial or 'phone', or set GYM_PHONE_DEVICE" >&2; exit 1; }
    dev=$(tool/adb-device.sh --emulator-only "{{device}}") || exit 1
    adb -s "$dev" reverse tcp:4119 tcp:4119 && adb -s "$dev" reverse tcp:4120 tcp:4120

# Install a built APK. Push + `pm install` rather than `adb install`: streamed
# install fails on some Wear devices. The remote path is per-target so two
# installs can run at once, and the staged copy is deleted afterwards — an APK
# is 25-45 MB release and 130-160 MB debug, and a watch fills up fast. The rm
# runs even when the install fails, so a bad build doesn't strand one either.
# `device` takes an adb serial, or the alias `watch` / `phone` to pick the one
# connected device of that form factor (see tool/adb-device.sh) — handy because
# a wireless-adb serial changes port on every reconnect. Both installs announce
# the resolved serial and model before touching anything: a silent install into
# the wrong device still prints "Success", which is how a build once went to the
# emulator while the handset sat there untouched.
[doc('Install the watch APK (build it first with watch-apk)')]
watch-install device=WEAR_DEVICE:
    #!/usr/bin/env bash
    set -uo pipefail
    test -n "{{device}}" || { echo "no device: pass an adb serial or 'watch', or set GYM_WEAR_DEVICE" >&2; exit 1; }
    dev=$(tool/adb-device.sh "{{device}}") || exit 1
    echo "→ installing gym-watch.apk to $(tool/adb-device.sh --describe "$dev")"
    adb -s "$dev" push {{APK_OUT}}/gym-watch.apk /data/local/tmp/gym-watch.apk || exit 1
    adb -s "$dev" shell pm install -r /data/local/tmp/gym-watch.apk; rc=$?
    adb -s "$dev" shell rm -f /data/local/tmp/gym-watch.apk
    exit $rc

[doc('Install the phone APK (build it first with phone-apk)')]
phone-install device=PHONE_DEVICE:
    #!/usr/bin/env bash
    set -uo pipefail
    test -n "{{device}}" || { echo "no device: pass an adb serial or 'phone', or set GYM_PHONE_DEVICE" >&2; exit 1; }
    dev=$(tool/adb-device.sh "{{device}}") || exit 1
    echo "→ installing gym-phone.apk to $(tool/adb-device.sh --describe "$dev")"
    adb -s "$dev" push {{APK_OUT}}/gym-phone.apk /data/local/tmp/gym-phone.apk || exit 1
    adb -s "$dev" shell pm install -r /data/local/tmp/gym-phone.apk; rc=$?
    adb -s "$dev" shell rm -f /data/local/tmp/gym-phone.apk
    exit $rc

# What adb can see, with each device's model and form factor — the serials to
# paste into the install / e2e recipes when an alias is ambiguous.
[doc('List connected devices with model and form factor')]
devices-list:
    #!/usr/bin/env bash
    set -uo pipefail
    # A for loop, not `... | while read`: `adb shell` reads stdin, so inside a
    # pipeline it swallows the remaining serials and only the first is listed.
    for s in $(adb devices | awk 'NR>1 && $2 == "device" { print $1 }'); do
      model=$(adb -s "$s" shell getprop ro.product.model 2>/dev/null | tr -d '\r')
      if adb -s "$s" shell pm list features 2>/dev/null | grep -q 'android.hardware.type.watch'; then
        kind=watch
      else
        kind=phone
      fi
      printf '%-24s %-22s %s\n' "$s" "$model" "$kind"
    done

# Build both APKs and install them. The builds run in sequence (they share
# build/ and the Gradle daemon), then both installs run concurrently — over
# wireless adb the transfer dominates, so overlapping them roughly halves it.
[doc('Build + install both APKs (installs run in parallel)')]
devices: watch-apk phone-apk
    #!/usr/bin/env bash
    set -uo pipefail
    just watch-install & w=$!
    just phone-install & p=$!
    rc=0
    wait $w || rc=1
    wait $p || rc=1
    exit $rc

# Phone integration test on a device/emulator. Uses GYM_PHONE_DEVICE unless a
# serial is passed; `adb devices` lists them.
[doc('Phone integration test on a device/emulator')]
e2e device=PHONE_DEVICE:
    #!/usr/bin/env bash
    set -uo pipefail
    test -n "{{device}}" || { echo "no device: pass an adb serial or 'phone', or set GYM_PHONE_DEVICE" >&2; exit 1; }
    dev=$(tool/adb-device.sh --emulator-only "{{device}}") || exit 1
    flutter test integration_test/routine_flow_test.dart -d "$dev"

# The phone run flow end to end: start from a routine, log sets through a
# circuit, finish, and find it in History. Same device argument as `e2e`.
[doc('Phone run-flow integration test on a device/emulator')]
e2e-run device=PHONE_DEVICE:
    #!/usr/bin/env bash
    set -uo pipefail
    test -n "{{device}}" || { echo "no device: pass an adb serial or 'phone', or set GYM_PHONE_DEVICE" >&2; exit 1; }
    dev=$(tool/adb-device.sh --emulator-only "{{device}}") || exit 1
    flutter test integration_test/run_flow_test.dart -d "$dev"

# Watch integration test on a Wear device/emulator (pass the adb serial, as for
# `e2e`). The test sets WorkoutBridge's platform-skip seam itself, so no
# permission dialog blocks the run.
[doc('Watch integration test on a Wear device/emulator')]
e2e-watch device=WEAR_DEVICE:
    #!/usr/bin/env bash
    set -uo pipefail
    test -n "{{device}}" || { echo "no device: pass an adb serial or 'watch', or set GYM_WEAR_DEVICE" >&2; exit 1; }
    dev=$(tool/adb-device.sh --emulator-only "{{device}}") || exit 1
    flutter test integration_test/watch_flow_test.dart -d "$dev"

# Web e2e in headless Chrome (needs the emulator suite running: just up)
e2e-web:
    @just _web-drive integration_test/web_flow_test.dart

# Account deletion against the real Auth + Firestore emulators. The unit tests
# fake Firestore; only this exercises reauthentication and user.delete().
[doc('Account-deletion e2e in headless Chrome (needs the emulator suite)')]
e2e-web-delete:
    @just _web-drive integration_test/account_deletion_web_test.dart

# Dialog widths at desktop size. Only the browser reaches the master-detail
# breakpoint — a phone, and an Android emulator even in landscape, render the
# narrow branch instead — so this is the only place the wide layout is checked.
[doc('Dialog-width e2e in headless Chrome (needs the emulator suite)')]
e2e-web-dialogs:
    @just _web-drive integration_test/dialog_width_web_test.dart

[doc('/connect deep link through sign-in, in headless Chrome (needs the emulator suite)')]
e2e-web-connect:
    @just _web-drive integration_test/connect_deep_link_web_test.dart

# Shared driver invocation for the web e2e targets.
[private]
_web-drive target:
    #!/usr/bin/env bash
    chromedriver --port=4444 & cdpid=$!
    trap 'kill $cdpid 2>/dev/null' EXIT
    sleep 1
    flutter drive --driver=test_driver/integration_test.dart \
      --target={{target}} -d web-server \
      --browser-name=chrome --headless --driver-port=4444 \
      --dart-define=SYNC_BACKEND=firestore --dart-define=FIREBASE_USE_EMULATOR=true

# Dev stack (Firebase auth/firestore emulators + web dev server on
# dev.local:4116) via process-compose — processes, ports and the
# already-running-emulator guard all live in process-compose.yaml.
#
# TUI off so this stays readable in an Emacs compilation buffer; the REST API on
# 4115 drives it from another shell, e.g. restart just the dev server after a
# dependency change:
#   process-compose process restart web -p 4115
# Run `process-compose up` by hand instead if you want the interactive TUI.
[doc('Dev stack: Firebase emulators + web dev server, via process-compose')]
up:
    process-compose up --tui=false --port 4115

# The MCP server. `mcp_server/` is a plain Dart package that reads the app's
# DTOs through a path dependency, so it resolves with `flutter pub get`.
[doc('MCP server on :4121 against the running emulators; MCP_DEV_UID picks the dev token account, else the only one')]
mcp:
    cd mcp_server && flutter pub get && \
      FIRESTORE_EMULATOR_HOST=127.0.0.1:4120 FIREBASE_AUTH_EMULATOR_HOST=127.0.0.1:4119 \
      MCP_PUBLIC_URL=http://dev.local:4121 MCP_APP_URL=http://dev.local:4116 \
      MCP_ALLOWED_HOSTS=dev.local \
      dart run bin/server.dart

[doc('MCP server: analyze + tests on throwaway emulators (stop `just up` first: same ports)')]
mcp-test:
    cd mcp_server && flutter pub get && dart analyze
    firebase emulators:exec --only auth,firestore --project demo-gym-tracker "cd mcp_server && dart test"

# `dart compile exe` refuses the server: sqlite3, reached through the app
# package, has a build hook. `dart build cli` runs it, for the host's
# architecture only.
[doc('MCP server: native bundle in mcp_server/build/server/bundle, which mcp_server/Containerfile packages')]
mcp-bundle:
    cd mcp_server && flutter pub get && dart build cli -o build/server

[doc('MCP smoke test: 401 challenge and both metadata documents; with MCP_TOKEN (or dev-token on the emulators) also initialize, tools/list, list_routines')]
mcp-smoke url="http://127.0.0.1:4121/mcp":
    #!/usr/bin/env bash
    set -euo pipefail
    origin="{{url}}"; origin="${origin%/mcp}"
    challenge=$(curl -sS -o /dev/null -D - "{{url}}" -H 'Content-Type: application/json' -d '{}' | grep -i '^www-authenticate:' || true)
    echo "$challenge" | grep -q 'resource_metadata=' || { echo "no resource_metadata challenge: $challenge" >&2; exit 1; }
    curl -fsS "$origin/.well-known/oauth-protected-resource/mcp" | jq -e '.resource and (.authorization_servers | length > 0)' >/dev/null
    curl -fsS "$origin/.well-known/oauth-authorization-server" | jq -e '.authorization_endpoint and .token_endpoint and (.code_challenge_methods_supported | index("S256"))' >/dev/null
    echo "discovery ok"
    token="${MCP_TOKEN:-}"
    if [ -z "$token" ] && [ "$origin" != "${origin#http://127.0.0.1}" ]; then token=dev-token; fi
    [ -n "$token" ] || exit 0
    headers=$(mktemp)
    trap 'rm -f "$headers"' EXIT
    session=()
    rpc() {
      curl -fsS "{{url}}" -H "Authorization: Bearer $token" \
        -H 'Content-Type: application/json' \
        -H 'Accept: application/json, text/event-stream' \
        "${session[@]}" -d "$1" "${@:2}"
    }
    rpc '{"jsonrpc":"2.0","id":1,"method":"initialize","params":{"protocolVersion":"2025-11-25","capabilities":{},"clientInfo":{"name":"smoke","version":"1"}}}' \
      -D "$headers" >/dev/null
    session=(-H "Mcp-Session-Id: $(sed -n 's/^mcp-session-id: *//Ip' "$headers" | tr -d '\r')")
    rpc '{"jsonrpc":"2.0","method":"notifications/initialized"}'
    rpc '{"jsonrpc":"2.0","id":2,"method":"tools/list"}' | grep -o '"name":"[a-z_]*"' | sort -u
    rpc '{"jsonrpc":"2.0","id":3,"method":"tools/call","params":{"name":"list_routines","arguments":{}}}'
    echo

# Build the prod web app (Firestore-direct). `flutter clean` first: the web
# plugin registrant is cached per build-config and can go stale across
# dart-define configs, silently dropping a plugin (e.g. shared_preferences)
# from the release bundle -> MissingPluginException / white screen at runtime.
[doc('Build the PROD web app (Firestore-direct)')]
web:
    flutter clean
    flutter build web --dart-define=SYNC_BACKEND=firestore {{BUILD_DEFINE}} {{MCP_DEFINE}}

# Build the web app against the LOCAL emulator suite, for serving on :4117.
# Distinct from `web`, which points the bundle at the PROD Firebase project —
# don't serve that one from the emulator or you'll write to real data.
[doc('Build the web app against the LOCAL emulator suite (serve on :4117)')]
web-emulator:
    flutter clean
    flutter build web --dart-define=SYNC_BACKEND=firestore {{BUILD_DEFINE}} \
      --dart-define=FIREBASE_USE_EMULATOR=true \
      --dart-define=MCP_SERVER_URL=http://dev.local:4121

# Build + deploy the web app and Firestore rules to Firebase (prod).
#
# Inherits `web`'s `flutter clean`, so this WIPES build/ — including any APK you
# just built. Build device APKs *after* deploying, never before, or use
# `release-all`, which sequences it for you.
[doc('Build + deploy the web app and Firestore rules to Firebase (prod)')]
deploy: web
    firebase deploy --only hosting,firestore:rules --project {{FIREBASE_PROJECT}}

# Which bundle is actually being served, against the commit you have checked out.
#
# Answers the question the build stamp exists for, without opening a browser —
# and unlike the account screen, it reads the bundle straight off Hosting, so it
# is immune to the service worker serving a stale main.dart.js to your tab.
# A mismatch after a deploy means the deploy didn't take; a match while the app
# still misbehaves means the *browser* is stale, not the server.
[doc('Compare the deployed web build against HEAD')]
live-build:
    #!/usr/bin/env bash
    set -uo pipefail
    url="https://{{FIREBASE_PROJECT}}.web.app/main.dart.js"
    live=$(curl -fsSL "$url" \
      | grep -oE '[0-9a-f]{7,}(-dirty)?-[0-9]{8}-[0-9]{4}' | sort -u | head -1)
    head=$(git rev-parse --short HEAD 2>/dev/null || echo nogit)
    if [ -z "$live" ]; then
      echo "no BUILD_ID found in the served bundle — deployed without the"
      echo "Justfile, or the stamp format changed (see BUILD_ID above)." >&2
      exit 1
    fi
    echo "served $live"
    echo "HEAD   $head"
    case "$live" in
      "$head"-*) echo "match" ;;
      *"-dirty-"*) echo "MISMATCH — and the served build is dirty" >&2; exit 1 ;;
      *) echo "MISMATCH — deploy, or check out the served commit" >&2; exit 1 ;;
    esac

# Ship everything, in the only order that works: `deploy` runs `flutter clean`
# and would destroy APKs built beforehand, so web goes first and the device
# builds follow. just runs dependencies in order, left to right.
[doc('Deploy web, then build + install both APKs (correct order)')]
release-all: deploy devices

# Regenerate the PWA icons into web/icons/ + web/favicon.png. Edit the script,
# never the PNGs. Dependency-free by design (no PIL/imagemagick on this host).
[doc('Regenerate the PWA icons in web/icons/ + web/favicon.png')]
icons:
    python3 tool/generate_web_icons.py

# Read a Firestore emulator path, e.g. `just fs-get users/<uid>/routines`.
# `Bearer owner` is the admin bypass — rules are enforced otherwise, even
# locally. Port/project are duplicated from firebase.json; a curl one-liner
# can't read it.
[doc('Read a Firestore emulator path, e.g. just fs-get users/<uid>/routines')]
fs-get path:
    curl -s -H 'Authorization: Bearer owner' \
      'http://127.0.0.1:4120/v1/projects/demo-gym-tracker/databases/(default)/documents/{{path}}'

# Pull the app's databases off a device into backups/ (gitignored), timestamped.
#
# Take one before installing a build that carries a schema migration: a
# migration runs once, in place, and no later release can undo it. `pm install
# -r` keeps app data, so the upgrade path is exactly what this protects.
#
# Two files come back, both plain SQLite:
#   *-drift.sqlite     the app's own database — what a migration rewrites
#   *-fscache.sqlite   Firestore's offline cache, i.e. a mirror of the server's
#                      users/{uid}/** as of the last sync. Not a restorable
#                      Firestore export, but the documents are all in there.
#
# `run-as` is what makes this work without root, and it needs a *debuggable*
# build. Release and debug APKs both are (android/app/src/release declares
# it); against one that isn't, it fails with "package not debuggable".
[doc('Back up a device app database into backups/')]
backup-device device=PHONE_DEVICE:
    #!/usr/bin/env bash
    set -uo pipefail
    test -n "{{device}}" || { echo "no device: pass an adb serial or 'phone', or set GYM_PHONE_DEVICE" >&2; exit 1; }
    dev=$(tool/adb-device.sh "{{device}}") || exit 1
    model=$(adb -s "$dev" shell getprop ro.product.model | tr -d '\r')
    echo "→ backing up {{APP_ID}} from $dev ($model)"
    mkdir -p backups
    stamp=$(date +%Y%m%d-%H%M%S)
    base="backups/${model// /_}-$stamp"
    adb -s "$dev" exec-out "run-as {{APP_ID}} cat app_flutter/gym_tracker.sqlite" > "$base-drift.sqlite" || exit 1
    test -s "$base-drift.sqlite" || { echo "empty drift backup — is the build debuggable?" >&2; rm -f "$base-drift.sqlite"; exit 1; }
    # The Firestore cache filename embeds the project id, percent-encoded.
    adb -s "$dev" exec-out "run-as {{APP_ID}} cat 'databases/firestore.%5BDEFAULT%5D.{{FIREBASE_PROJECT}}.%28default%29'" > "$base-fscache.sqlite"
    test -s "$base-fscache.sqlite" || rm -f "$base-fscache.sqlite"
    # `user_version` is a big-endian u32 at offset 60 of the SQLite header, so
    # the schema version is readable without sqlite3 — which is not in the env.
    for f in "$base"-*.sqlite; do
      echo "  $f ($(stat -c %s "$f") bytes, schema v$(od -An -tu4 -j60 -N4 --endian=big "$f" | tr -d ' '))"
    done

# Push a backup back onto a device, replacing the app's database.
#
# Stops the app first — SQLite in another process would otherwise keep the old
# file open and write over what we just restored. The app recreates its
# connection on next launch.
[doc('Restore a backup onto a device, e.g. just restore-device backups/SM-S921B-…-drift.sqlite')]
restore-device file device=PHONE_DEVICE:
    #!/usr/bin/env bash
    set -uo pipefail
    test -f "{{file}}" || { echo "no such backup: {{file}}" >&2; exit 1; }
    test -n "{{device}}" || { echo "no device: pass an adb serial or 'phone', or set GYM_PHONE_DEVICE" >&2; exit 1; }
    dev=$(tool/adb-device.sh "{{device}}") || exit 1
    model=$(adb -s "$dev" shell getprop ro.product.model | tr -d '\r')
    echo "→ restoring {{file}} to $dev ($model) — the app's current database will be replaced"
    adb -s "$dev" shell am force-stop {{APP_ID}}
    adb -s "$dev" push "{{file}}" /data/local/tmp/restore.sqlite || exit 1
    adb -s "$dev" shell "run-as {{APP_ID}} cp /data/local/tmp/restore.sqlite app_flutter/gym_tracker.sqlite"; rc=$?
    adb -s "$dev" shell rm -f /data/local/tmp/restore.sqlite
    exit $rc

# flutter clean
clean:
    flutter clean
