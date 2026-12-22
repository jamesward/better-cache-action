# better-cache-action

A GitHub Action that caches the dependencies of an sbt or Maven build so that CI stops depending on Maven Central
answering, and stops tripping its rate limits (HTTP 429).

```yaml
steps:
- uses: actions/checkout@v7
- uses: actions/setup-java@v6
  with:
    distribution: temurin
    java-version: 25
- uses: jamesward/better-cache-action@v1
- run: ./sbta "Test / compile; testFull"
```

Use it instead of `actions/setup-java`'s `cache:` input, after `setup-java`.

## Why

`setup-java`'s `cache: sbt` and `cache: maven` key the cache on a hash of the build files and have no restore keys
([on purpose](https://github.com/actions/setup-java/issues/269)). Every dependency update changes the key, so the next
run starts from an empty cache and downloads everything from Maven Central again, which is exactly when Maven Central
rate-limits shared runner IPs. `cache: sbt` also leaves out `~/.cache/sbt/boot`, where sbt 2 (and the `sbt`/`sbta`
launchers) keep sbt itself, so every such run downloads sbt too. With sbt 2's thin client that can take longer than the
300 seconds it waits for the server to start (`sbt server did not start within 300 seconds`).

## What it does

- **A cache that keeps what it has.** The key is the build tool, the runner, `key` and a hash of the build files. On a
  miss it restores the newest cache with the same prefix, so a dependency update downloads only what changed, and the
  job saves the result under the new key.
- **Saved only on the default branch.** By default, only pushes to the default branch save. Other branches, and pull
  requests, restore the default branch's cache (GitHub lets every branch read it) and don't use up the repository's
  cache quota.
- **Google's Maven Central mirror first**, with Maven Central as the fallback for anything the mirror doesn't have yet
  (a release from the last few hours):
  - sbt: `~/.sbt/repositories` lists the mirror before Maven Central, `sbt.override.build.repos=true` goes in
    `~/.config/sbt/sbtopts`, and `SBT_LAUNCH_REPO` points the `sbt` and `sbta` launcher scripts at the mirror for
    `sbt-launch.jar`. If `~/.sbt/repositories` already exists, it's left alone.
  - Maven: a global settings file with the mirror in an active profile, passed in `MAVEN_ARGS` (`-gs`), so the user
    settings that `setup-java` writes still apply, and `MVNW_REPOURL` for the Maven wrapper's download of Maven.

What it caches:

| Build tool | Paths |
|---|---|
| sbt | `~/.cache/sbt/boot`, `~/.cache/coursier`, `~/.ivy2/cache`, `~/.sbt` (not `~/.sbt/repositories`, sbt server sockets or lock files) |
| Maven | `~/.m2/repository` (not `-SNAPSHOT` versions), `~/.m2/wrapper` |

Gradle builds don't need it: use [`gradle/actions/setup-gradle`](https://github.com/gradle/actions), and declare the
mirror in `settings.gradle.kts`.

## Inputs

| Input | Default | |
|---|---|---|
| `build-tool` | `auto` | `sbt` for a `build.sbt` or `project/build.properties`, `maven` for a `pom.xml`, or set it. |
| `working-directory` | `.` | The build's directory. |
| `key` | the job's id | Jobs with the same key share one cache. Give jobs that download different dependencies (a JVM job and a Scala Native job) different keys; the job id already does. |
| `mirror` | `true` | `false` for a build that needs its own resolvers: with the mirror on, sbt ignores the build's `resolvers`. |
| `save` | on a push to the default branch | `true` or `false` to override. |

Output: `cache-hit`, `true` when the cache for exactly these build files was restored.

## Limits

- A run whose build files match a saved cache exactly doesn't save, so files that only a later step downloads (a Scala
  2.12 compiler bridge, the Scala.js linker) are added only by the next dependency update. They then come from the
  mirror.
- The cache only grows. When restoring gets slow, delete the entries (`gh cache delete --all`); the next default
  branch run rebuilds them.
- A nested sbt, such as the one `scripted` starts for sbt plugin tests, ignores `~/.config/sbt/sbtopts` and keeps the
  build's resolvers.
- Merges must start the default branch's CI, or the cache never learns about a dependency update. Merges made with the
  workflow's own `GITHUB_TOKEN` don't.
- Linux runners.

The approach follows Adam Warski's
[shared dependencies cache for sbt builds](https://gist.github.com/adamw/538587feb825c8aa361792e9b2f2b794), simplified
for builds with one or a few jobs: it leaves out that write-up's prefetch job and per-job deltas, which pay off for large
matrices.

## Releases

Tags `vX.Y.Z`, with the major tag `vX` moved to the newest release.
