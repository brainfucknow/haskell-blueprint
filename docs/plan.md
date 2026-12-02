# Plan

## Verified facts (checked 2026-12-01, not from memory)

- Stable `generator-jhipster` is 9.4.0 (npm `latest`). It generates Spring
  Boot 4.1.1 and needs Node `^22.18.0 || >=24.11.0`.
- The blueprint documentation was read from its source in the
  `jhipster/jhipster.github.io` repository (`docs/modules/creating-a-blueprint.mdx`),
  because `www.jhipster.tech` is blocked in the development sandbox.
- The scaffold command is `jhipster generate-blueprint`. The scaffold in this
  repository was produced by it, JavaScript flavour, with a CLI
  (`jhipster-servant`).
- Structure follows `generator-jhipster-nodejs` 4.2.0, the NestJS blueprint
  maintained in the JHipster organisation and built on 9.4.0:
  - `server` is a full replacement that only composes with a blueprint owned
    generator (`servant-server`), which writes the backend and the entities.
  - `client`, `cypress`, `docker` and `ci-cd` are side-by-side generators.
  - Entity files are written from `WRITING_ENTITIES`, registration into shared
    files happens in `POST_WRITING_ENTITIES` through needles.
    `generator-jhipster-rust` 1.0.1 was read for comparison.
- Toolchain for generated apps: GHC 9.10.3, cabal-install 3.14, HLint 3.10,
  Fourmolu 0.19.0.1.
- The HTTP contract is in [`api-contract.md`](api-contract.md).

## Architecture of a generated app

```
.yo-rc.json, .jhipster/*.json      JHipster configuration
package.json, src/main/webapp      stock JHipster client, unchanged
src/test/javascript/cypress        stock Cypress suite
server/
  <baseName>.cabal, cabal.project, cabal.project.freeze
  .env.example, Dockerfile, fourmolu.yaml, .hlint.yaml
  app/Main.hs
  src/JHipster/**                  library modules, copied once, not per entity
  src/App/Model.hs                 Persistent schema, loads models/*  (needle)
  src/App/Api.hs                   top-level Servant API type          (needle)
  src/App/Enum/<Enum>.hs           one sum type per JDL enum
  src/App/Domain/<Entity>.hs       wire type, JSON, validation
  src/App/Repository/<Entity>.hs   Esqueleto queries
  src/App/Web/Rest/<Entity>.hs     Servant API type and handlers
  src/App/Service/**               only with the service and dto options
  models/<Entity>.persistentmodels
  migrations/index.txt             apply order                         (needle)
  migrations/*.sql                 versioned, never rewritten
  migrations/schema-state.json     what the generator already emitted
  test/**                          hspec, one integration spec per entity
docker/                            compose files for PostgreSQL and the app
```

- Handlers run in `AppM`, a newtype over `ReaderT Env IO`.
- Errors are a typed `AppError` rendered as problem JSON in one place.
- Migrations: the generator diffs the wanted schema against
  `schema-state.json` and writes a new SQL file per changed entity. Existing
  files are never part of the write set. The runner applies files from
  `index.txt` in order and records them in a `schema_migrations` table.

## Milestones

Each one ends with the generator tests, the sample test and a commit.

1. Scaffold and CI. Blueprint skeleton, reference JDL, contract recording,
   this plan, GitHub Actions.
2. Bare server. Config, `AppM`, problem JSON, migrations runner, health and
   info, static files, out-of-scope checks.
3. Auth and users. JWT, account routes, user management, authorities.
4. Entity fields. All field types, validations, CRUD without relationships.
5. Relationships. One-to-one, many-to-one, one-to-many, many-to-many, User.
6. Pagination and sorting. `X-Total-Count`, `Link`, sort parsing, eager load.
7. DTO and service options.
8. Docker. Dockerfile, compose, generated app CI workflow.
9. Docs. README, type mapping, known gaps, deviations.

## Decisions taken inside the fixed frame

| Topic                                                     | Decision                                                 | Why                                                                                                                                              |
| --------------------------------------------------------- | -------------------------------------------------------- | ------------------------------------------------------------------------------------------------------------------------------------------------ |
| Migrations                                                | Versioned SQL, as fixed. Liquibase reuse is not proposed | Liquibase needs a JVM at deploy time, and the incremental changelogs are XML tied to Hibernate types                                             |
| Admin UI                                                  | `withAdminUi` is forced to `false`                       | Metrics, logs, configuration and API docs pages need Spring actuator endpoints that are outside the v1 scope. The NestJS blueprint does the same |
| Mail                                                      | Activation and reset mails are logged, not sent          | Mail delivery is not in the v1 list. The keys are in the log and the database                                                                    |
| Fake data                                                 | Not generated                                            | The stock Cypress suite creates its own data                                                                                                     |
| Entity ids                                                | `Long` ids only                                          | The reference JDL has no custom ids. Other id types stop generation with a message                                                               |
| Entity options `filter`, `search`, `readOnly`, `embedded` | Stop generation with a message                           | Not in the v1 list                                                                                                                               |
| Regex engine for `pattern`                                | `regex-tdfa` (POSIX ERE)                                 | Pure Haskell, no C dependency. Java-only syntax is listed in the README as a gap                                                                 |

## Status

All nine milestones are implemented. Verified on 2026-12-01 with
`scripts/sample-test.sh` for each client, against PostgreSQL 16:

| Check                                                            | Angular      | React        | Vue          |
| ---------------------------------------------------------------- | ------------ | ------------ | ------------ |
| `jhipster --blueprints servant import-jdl samples/reference.jdl` | passes       | passes       | passes       |
| Second generation changes nothing                                | passes       | passes       | passes       |
| Fourmolu check and HLint                                         | clean        | clean        | clean        |
| `cabal build all` with `-Wall -Werror`                           | passes       | passes       | passes       |
| hspec suite                                                      | 166 examples | 166 examples | 166 examples |
| Stock Cypress suite                                              | 100 of 100   | 93 of 93     | 93 of 93     |

Also verified by hand: an entity added to the generated Angular application
(`Invoice`, with a relationship) adds two migration files, leaves the earlier
ones untouched, and the application builds and passes its 179 examples.

The GitHub Actions workflow of this repository ran the same checks on a clean
runner for commit `4248115`: generator tests and the three sample jobs passed
(Cypress from `cypress/included:16.0.0`, Chrome 153).

Not verified:

- The workflow written for generated applications (`jhipster ci-cd`) has not
  run on GitHub. Its steps are the ones the sample test runs, with Electron as
  the Cypress browser, which passed locally for the Vue sample.
- The Docker image has not been built. Only `docker build --check` and
  `docker compose config` ran, because package mirrors are not reachable from
  build containers in the development sandbox.

Milestones 2 to 7 were developed together and are in one commit. The library
modules, the entity templates and the generator code depend on each other too
much to split them afterwards into commits that each build.

## Open questions

None of these changes scope, so work continues. They are listed for review.

1. The development sandbox blocks `downloads.haskell.org` and
   `download.cypress.io`. GHC and Cabal were copied out of the official
   `haskell:9.10.3` image, and Cypress ran from `cypress/included:16.0.0`
   (`CYPRESS_DOCKER_IMAGE` of the sample script). CI on GitHub uses
   `haskell-actions/setup` and the normal Cypress download.
2. The reference answers `500` for unique and foreign key violations and for
   unknown sort properties. The backend follows the contract for constraint
   violations (the stock clients show the same error toast) and answers `400`
   for unknown sort properties. See `deviations.md`.
3. Whether activation and reset mails should be sent over SMTP in a later
   version.
4. Stock JHipster 9.4.0 adds `"defaultCommand": "app"` to `.yo-rc.json` on the
   second JDL import of any application, with or without this blueprint. Three
   attempts to store it on the first run from the blueprint had no effect, so
   the idempotency check of the sample script does not count that one line.
5. The blueprint is not published to npm. It is licensed under Apache-2.0,
   like JHipster and its official blueprints.
