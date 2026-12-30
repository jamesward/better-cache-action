# better-cache-action

A GitHub Action that caches the dependencies of an sbt or Maven build so that CI stops depending on Maven Central
answering, and stops tripping its rate limits (HTTP 429). For a [Blood](https://github.com/anomalyco/blood) build, it
caches the compiled code and test results, so a run only compiles and tests what changed ([Blood](#blood)).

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

| Blood | `~/.cache/blood` (not `v1/ws`, `v1/tmp`, `v1/locks`) and the store in `BLOOD_DB` |

Gradle builds don't need it: use [`gradle/actions/setup-gradle`](https://github.com/gradle/actions), and declare the
mirror in `settings.gradle.kts`.

## Inputs

| Input | Default | |
|---|---|---|
| `build-tool` | `auto` | `sbt` for a `build.sbt` or `project/build.properties`, `maven` for a `pom.xml`, `blood` for a `workspace.blood` or `package.blood`, or set it. |
| `working-directory` | `.` | The build's directory. |
| `key` | the job's id | Jobs with the same key share one cache. Give jobs that download different dependencies (a JVM job and a Scala Native job) different keys; the job id already does. |
| `mirror` | `true` | `false` for a build that needs its own resolvers: with the mirror on, sbt ignores the build's `resolvers`. |
| `save` | on a push to the default branch | `true` or `false` to override. |

Output: `cache-hit`, `true` when the cache for exactly these build files (for Blood, this commit) was restored.

## Blood

```yaml
steps:
- uses: actions/checkout@v7
- run: sudo apt-get update && sudo apt-get install -y --no-install-recommends clang lld
- uses: anomalyco/blood/.github/actions/setup-blood@v0.0.27
- uses: jamesward/better-cache-action@v1
- run: blood pkg fetch
- run: blood check
- run: blood test
```

Blood remembers each test that passed, under a key made of the compiler, the `BLOOD_*` settings and everything the
test reaches, and doesn't run it again while that key holds. A change runs only the tests whose code it reaches, and a
new Blood release runs them all. Blood keeps these results, with the compiled code, in a store that it ties to the
checkout (its inode and creation time), so a fresh clone in CI never finds the store in its cache directory. The action
sets `BLOOD_DB` to a store outside the checkout (`~/.cache/blood-db/<key>`, unless `BLOOD_DB` is already set), which
works across clones at the same path, and caches it with `~/.cache/blood`.

- **The key is the commit.** Every default branch run saves its results under a new key (the toolchain pin and the
  commit), restoring the newest cache for the same pin first. A new pin starts from an empty cache.
- **What Blood replays.** Tests that start processes or use fibers always run. Tests that make network calls are
  replayed while their code doesn't change, so a test against a live service doesn't notice the service changing.
  Environment variables other than `BLOOD_*` aren't part of a result's key, so give a job that sets one (a gated test)
  its own `key`. `BLOOD_NO_VERDICT_CACHE=1` runs every test.
- **Size.** Blood prunes its cache past 10 GiB (`BLOOD_CACHE_MAX_GB`); GitHub keeps 10 GB of caches per repository and
  drops the least recently used.
- setup-blood caches the toolchain (`~/.blood`) itself. Its own package cache (`~/.cache/blood/pkgs`) is a path Blood no
  longer uses, so it never saves; the packages are in `~/.cache/blood/v1/pkgs`, which this action caches.

## Limits

- A run whose build files match a saved cache exactly doesn't save (sbt and Maven), so files that only a later step downloads (a Scala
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
