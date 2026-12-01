# Plan

## Verified facts (checked 2026-12-01, not from memory)

- Stable `generator-jhipster` is 9.4.0 (npm `latest`). It generates Spring
  Boot 4.1.1 and needs Node `^22.18.0 || >=24.11.0`.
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

## Open questions

None of these changes scope, so work continues. They are listed for review.

1. This sandbox blocks `downloads.haskell.org` and `download.cypress.io`.
   GHC and the Cypress binary are taken from the official Docker images
   (`haskell:9.10.3`, `cypress/included`) here. CI on GitHub uses
   `haskell-actions/setup` and the normal Cypress download.
2. The reference answers `500` for unique and foreign key violations and for
   unknown sort properties. The backend follows the contract for constraint
   violations (the stock clients show the same error toast) and answers `400`
   for unknown sort properties. See `deviations.md`.
3. Whether activation and reset mails should be sent over SMTP in a later
   version.
