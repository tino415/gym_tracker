#!/usr/bin/env bash
# Runs on the host: builds the phone and watch bundles from main in the
# main checkout's app container and uploads them to Play's internal tracks.
#
#   tool/play-release.sh [--dry-run]
#
# --dry-run stops after printing the versionName and both versionCodes.
set -euo pipefail
shopt -s inherit_errexit

package=com.otin.gym_tracker
key=$HOME/.android/play-service-account.json
tool_dir=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
main_checkout=$(realpath "$(git -C "$tool_dir" rev-parse --path-format=absolute --git-common-dir)/..")
bundle_dir=build/app/outputs/bundle/release

main() {
  local dry_run=false version_name phone_code watch_code
  case ${1:-} in
    "") ;;
    --dry-run) dry_run=true ;;
    *) echo "usage: tool/play-release.sh [--dry-run]" >&2; return 2 ;;
  esac
  cd "$main_checkout"
  refuse_unless_clean_main
  if [ -z "${PLAY_RELEASE_PULLED:-}" ]; then
    git pull --rebase
    PLAY_RELEASE_PULLED=1 exec "$main_checkout/tool/play-release.sh" "$@"
  fi
  refuse_unless_ci_passed "$(git rev-parse HEAD)"
  version_name=$(pubspec_version_name)
  refuse_when_on_play "$version_name"
  phone_code=$(phone_version_code)
  watch_code=$((phone_code + 1))
  echo "versionName $version_name, phone versionCode $phone_code, watch versionCode $watch_code"
  "$dry_run" && return
  start_app_container
  bundles=$(mktemp -d)
  trap 'rm -r "$bundles"' EXIT
  build_bundles "$bundles" "$phone_code" "$watch_code"
  upload internal "$bundles/phone-release.aab" "$phone_code"
  upload wear:internal "$bundles/watch-release.aab" "$watch_code"
}

refuse_unless_clean_main() {
  local branch dirty
  branch=$(git symbolic-ref --short HEAD 2> /dev/null || echo "a detached HEAD")
  if [ "$branch" != main ]; then
    echo "Refusing to release, the checkout is on $branch, not main" >&2
    return 1
  fi
  dirty=$(git status --porcelain)
  if [ -n "$dirty" ]; then
    echo "Refusing to release, the checkout has changes:" >&2
    echo "$dirty" >&2
    return 1
  fi
}

refuse_unless_ci_passed() {
  local head=$1 ci
  ci=$(gh run list --workflow ci.yml --branch main --event push --commit "$head" \
    --json status,conclusion \
    --jq 'if length == 0 then "" else .[0] | "\(.status) \(.conclusion)" end')
  if [ "$ci" != "completed success" ]; then
    echo "Refusing to release, CI on $head is: ${ci:-not run}" >&2
    return 1
  fi
}

pubspec_version_name() {
  local name
  name=$(sed -n 's/^version: *\([^+]*\).*/\1/p' pubspec.yaml)
  if ! grep -qxE '[0-9]+\.[0-9]+\.[0-9]+' <<<"$name"; then
    echo "Refusing to release, pubspec.yaml's version: has no versionName like 1.2.3" >&2
    return 1
  fi
  echo "$name"
}

refuse_when_on_play() {
  local version_name=$1 names
  names=$("$tool_dir/play-upload.sh" --release-names "$key" "$package")
  if grep -qxF "$version_name" <<<"$names"; then
    echo "Refusing to release, $version_name is already on Play: bump version: in pubspec.yaml" >&2
    return 1
  fi
}

phone_version_code() {
  local from_commits next_on_play
  from_commits=$((2 * $(git rev-list --count HEAD)))
  next_on_play=$("$tool_dir/play-upload.sh" --next-code "$key" "$package")
  echo $((from_commits > next_on_play ? from_commits : next_on_play))
}

start_app_container() {
  export XDG_RUNTIME_DIR=${XDG_RUNTIME_DIR:-/run/user/$(id -u)}
  [ -z "$(app_container)" ] || return 0
  timeout 1800 dev-compose up -d --build
  if [ -z "$(app_container)" ]; then
    echo "The app container of $main_checkout did not start" >&2
    return 1
  fi
}

app_container() {
  podman ps --quiet \
    --filter label=com.docker.compose.service=app \
    --filter "label=com.docker.compose.project.working_dir=$main_checkout"
}

build_bundles() {
  local bundles=$1 phone_code=$2 watch_code=$3
  dev-run just phone-aab "$phone_code"
  cp "$bundle_dir/phone-release.aab" "$bundles/"
  dev-run just watch-aab "$watch_code"
  cp "$bundle_dir/watch-release.aab" "$bundles/"
}

upload() {
  local track=$1 bundle=$2 code=$3
  "$tool_dir/play-upload.sh" "$key" "$package" "$track" "$bundle" && return
  echo "The upload to $track failed. The built bundles stay in $(dirname "$bundle")." >&2
  echo "If it committed versionCode $code as a draft, release that draft once its cert matches the pin:" >&2
  echo "  $tool_dir/play-upload.sh --release-draft $key $package $track $code" >&2
  echo "Otherwise upload the bundle again:" >&2
  echo "  $tool_dir/play-upload.sh $key $package $track $bundle" >&2
  trap - EXIT
  return 1
}

main "$@"
exit
