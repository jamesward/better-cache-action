#!/usr/bin/env bash
# The steps of better-cache-action (see README.md):
#   better-cache.sh config   detects the build tool and writes the cache paths, key and restore key to $GITHUB_OUTPUT
#   better-cache.sh mirror   makes the build tool download from Google's Maven Central mirror first
# Inputs come from the environment: BUILD_TOOL, KEY, WORKING_DIRECTORY.
set -euo pipefail

MIRROR="https://maven-central.storage-download.googleapis.com/maven2"
CACHE_VERSION="v1"

cd "${WORKING_DIRECTORY:-.}"

detect_tool() {
  case "${BUILD_TOOL:-auto}" in
    sbt|maven) echo "$BUILD_TOOL"; return ;;
    auto) ;;
    *) echo "::error::better-cache-action: build-tool must be auto, sbt or maven, not '$BUILD_TOOL'" >&2; exit 1 ;;
  esac
  local sbt=0 maven=0
  { [[ -f build.sbt ]] || [[ -f project/build.properties ]]; } && sbt=1
  [[ -f pom.xml ]] && maven=1
  if [[ $sbt == 1 && $maven == 1 ]]; then
    echo "::error::better-cache-action: found both an sbt and a Maven build in '$PWD'; set build-tool" >&2; exit 1
  elif [[ $sbt == 1 ]]; then echo sbt
  elif [[ $maven == 1 ]]; then echo maven
  elif [[ -f settings.gradle.kts || -f settings.gradle || -f build.gradle.kts || -f build.gradle ]]; then
    echo "::error::better-cache-action: Gradle builds don't need this action; use gradle/actions/setup-gradle" >&2; exit 1
  else
    echo "::error::better-cache-action: no sbt build (build.sbt, project/build.properties) or Maven build (pom.xml) in '$PWD'" >&2; exit 1
  fi
}

# The files that pin the build's dependencies, so the key changes when they do.
build_files() {
  local tool="$1"
  if [[ $tool == sbt ]]; then
    find . \( -name target -o -name .git -o -name node_modules \) -prune -o -type f \
      \( -name '*.sbt' -o -path '*/project/build.properties' -o -path '*/project/*.scala' \) -print
    [[ -f sbta ]] && echo ./sbta
    [[ -f sbt ]] && echo ./sbt
  else
    find . \( -name target -o -name .git -o -name node_modules \) -prune -o -type f \
      \( -name pom.xml -o -path '*/.mvn/wrapper/maven-wrapper.properties' -o -path '*/.mvn/extensions.xml' \) -print
  fi
  return 0
}

config() {
  local tool hash prefix
  tool="$(detect_tool)"
  hash="$(build_files "$tool" | LC_ALL=C sort | xargs -r -d '\n' sha256sum | sha256sum | cut -c1-16)"
  prefix="better-cache-$CACHE_VERSION-$tool-${RUNNER_OS:-Linux}-${RUNNER_ARCH:-X64}-${KEY}-"
  {
    echo "tool=$tool"
    echo "key=$prefix$hash"
    echo "restore-key=$prefix"
    echo "paths<<EOF"
    if [[ $tool == sbt ]]; then
      # ~/.cache/sbt/boot: sbt 2's launcher, sbtn, sbta and sbt itself; ~/.sbt: sbt 1's boot and global plugins.
      # Not sbt 2's disk cache (~/.cache/sbt/v2): it holds task results, not downloads.
      printf '%s\n' "$HOME/.cache/sbt/boot" "$HOME/.cache/coursier" "$HOME/.ivy2/cache" "$HOME/.sbt" \
        "!$HOME/.sbt/repositories" "!$HOME/.sbt/**/server" "!$HOME/.sbt/**/*.lock" "!$HOME/.ivy2/cache/**/ivydata-*.properties"
    else
      printf '%s\n' "$HOME/.m2/repository" "$HOME/.m2/wrapper" "!$HOME/.m2/repository/**/*-SNAPSHOT"
    fi
    echo "EOF"
  } >> "$GITHUB_OUTPUT"
  echo "better-cache-action: $tool build, key $prefix$hash"
}

mirror_sbt() {
  local repos="$HOME/.sbt/repositories" sbtopts="${XDG_CONFIG_HOME:-$HOME/.config}/sbt/sbtopts"
  if [[ -f $repos ]] && ! grep -q 'google-maven-central' "$repos"; then
    echo "::warning::better-cache-action: $repos already exists; leaving it as it is, so sbt doesn't use the mirror"
    return
  fi
  mkdir -p "$(dirname "$repos")" "$(dirname "$sbtopts")"
  printf '%s\n' '[repositories]' '  local' "  google-maven-central: $MIRROR/" '  maven-central' > "$repos"
  # Without it, the build's resolvers (Maven Central) win over ~/.sbt/repositories.
  grep -qx -- '-Dsbt.override.build.repos=true' "$sbtopts" 2>/dev/null || echo '-Dsbt.override.build.repos=true' >> "$sbtopts"
  # The launcher scripts (sbt, sbta) download sbt-launch.jar from here.
  [[ -n ${SBT_LAUNCH_REPO:-} ]] || echo "SBT_LAUNCH_REPO=$MIRROR" >> "$GITHUB_ENV"
  echo "better-cache-action: sbt downloads from $MIRROR first, then Maven Central"
}

mirror_maven() {
  local settings="$RUNNER_TEMP/better-cache-action/settings.xml"
  mkdir -p "$(dirname "$settings")"
  cat > "$settings" <<EOF
<settings>
  <!-- better-cache-action: prefer Google's Maven Central mirror; Maven Central stays the fallback. -->
  <profiles>
    <profile>
      <id>google-maven-central</id>
      <repositories>
        <repository><id>google-maven-central</id><url>$MIRROR/</url><snapshots><enabled>false</enabled></snapshots></repository>
      </repositories>
      <pluginRepositories>
        <pluginRepository><id>google-maven-central</id><url>$MIRROR/</url><snapshots><enabled>false</enabled></snapshots></pluginRepository>
      </pluginRepositories>
    </profile>
  </profiles>
  <activeProfiles><activeProfile>google-maven-central</activeProfile></activeProfiles>
</settings>
EOF
  # Global settings, so the user settings that setup-java writes (~/.m2/settings.xml) still apply.
  echo "MAVEN_ARGS=${MAVEN_ARGS:+$MAVEN_ARGS }-gs $settings" >> "$GITHUB_ENV"
  # The Maven wrapper downloads Maven itself from here.
  [[ -n ${MVNW_REPOURL:-} ]] || echo "MVNW_REPOURL=$MIRROR" >> "$GITHUB_ENV"
  echo "better-cache-action: Maven downloads from $MIRROR first, then Maven Central"
}

case "${1:-}" in
  config) config ;;
  mirror) if [[ "$(detect_tool)" == sbt ]]; then mirror_sbt; else mirror_maven; fi ;;
  *) echo "usage: better-cache.sh config|mirror" >&2; exit 1 ;;
esac
