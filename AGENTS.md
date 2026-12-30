# AGENTS.md

`better-cache-action`: a composite GitHub Action (`action.yml`, `better-cache.sh`) that caches sbt and Maven dependencies across dependency updates and prefers Google's Maven Central mirror, and caches a Blood build's compiled code and test results. [`README.md`](README.md) describes it for users.

## Skills

Follow the `zen-of-projects` Skill. There's no build here, so no Skills dependency: read the Skills from a clone of `jamesward/skills` (`skills/zen-of-projects/SKILL.md`).

## MCP

`javadocs` (`https://www.javadocs.dev/mcp`), for the fixtures' versions, configured in `.mcp.json` and `.kiro/settings/mcp.json` (enabled in `.claude/settings.json`). In Claude Code its tools are deferred: load them with ToolSearch.

## Build, test & dev

- Full validation is CI (`.github/workflows/test.yml`): `shellcheck --severity=warning better-cache.sh`, and the action run against the sbt, Maven and Blood builds in `test/`, checking that the sbt and Maven downloads came from the mirror and that the Blood store is outside the checkout. Locally, run `shellcheck` and the two test builds with a scratch `HOME`.
- `test/blood` is a fixture too: keep its `toolchain:` pin and the `setup-blood` tag in the workflow at the latest Blood release.
- `test/sbt` and `test/maven` are fixtures. Keep their sbt, Scala, Maven, Maven wrapper, plugin and library versions at the latest stable releases, and `test/sbt/sbta` and `test/sbt/sbta.bat` at the latest sbta release. The factory sync only updates root launchers, so the routine updates these: the newest `vX.Y.Z` tag from `git ls-remote --tags https://github.com/jamesward/sbta`, then `curl -fsSL -o test/sbt/sbta https://github.com/jamesward/sbta/releases/download/<tag>/sbta` (and `sbta.bat`), keeping the executable bit.
- The cache's behavior across runs (restore from a saved entry, save only on `main`) only shows in a second CI run on `main`: re-run the workflow and check that the restore step says `Cache restored from key: better-cache-v1-...`, and for Blood that the test reports `cached=1`.

## Maintenance routine

`.factory/MAINTENANCE.md`.

## Exceptions

- **Public API:** the inputs, their defaults, the cache paths, the key format and the mirror setup are what every workflow using `@v1` gets on its next run. Changing any of them changes every user's CI: make such changes in their own PR labeled `needs-human`. Changing the cache paths or key format needs a new `CACHE_VERSION` in `better-cache.sh`.
- **Releases:** manual. Tag `vX.Y.Z` and move the major tag `vX`; never tag in the maintenance routine.
- **Action versions are dependencies:** `actions/cache` in `action.yml` and the actions in the workflow, at their latest major (`git ls-remote --tags https://github.com/<owner>/<action>`).
