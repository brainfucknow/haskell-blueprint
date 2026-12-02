# generator-jhipster-servant

A [JHipster](https://www.jhipster.tech/) blueprint that replaces the Spring Boot
server with a Haskell [Servant](https://www.servant.dev/) server. The stock
JHipster Angular, React and Vue clients talk to the generated backend without
changes to their API calls.

- JHipster: `generator-jhipster` 9.4.0
- Backend: GHC 9.10.3, Cabal with a committed freeze file, Servant, Warp,
  Aeson, Persistent with Esqueleto, servant-auth for JWT, hspec
- Database: PostgreSQL

The HTTP behaviour follows a contract recorded from a stock JHipster
application: [`docs/api-contract.md`](docs/api-contract.md). Deliberate
differences are in [`docs/deviations.md`](docs/deviations.md).

## Install

The blueprint is not published to npm yet. Install it from a checkout:

```bash
npm install -g generator-jhipster@9.4.0
git clone https://github.com/brainfucknow/haskell-blueprint.git generator-jhipster-servant
cd generator-jhipster-servant
npm install
npm link
```

`npm link` makes the package visible to JHipster under its name,
`generator-jhipster-servant`. Keep that name for the folder of the checkout as
well: Yeoman derives the namespace of the generators from it, and the
generator tests need it.

To build and run a generated application you also need:

| Tool                      | Version                                           | Used for                                                           |
| ------------------------- | ------------------------------------------------- | ------------------------------------------------------------------ |
| Node.js                   | `^22.18.0` or `>=24.11.0`                         | JHipster and the client                                            |
| GHC                       | 9.10.3                                            | the backend                                                        |
| cabal-install             | 3.14 or newer                                     | the backend                                                        |
| PostgreSQL client library | `libpq-dev` and `pkg-config` on Debian and Ubuntu | linking the backend                                                |
| PostgreSQL                | 14 or newer                                       | running the backend and its tests                                  |
| Fourmolu                  | 0.19.0.1                                          | `npm run backend:format:check`                                     |
| HLint                     | 3.10                                              | `npm run backend:lint`                                             |
| Docker                    | optional                                          | PostgreSQL from `docker/postgresql.yml`, and the application image |

[GHCup](https://www.haskell.org/ghcup/) installs GHC and Cabal:
`ghcup install ghc 9.10.3 --set && ghcup install cabal 3.14.2.0 --set`.

## Usage

Generate an application in an empty directory, from prompts or from a JDL
file:

```bash
jhipster --blueprints servant
jhipster --blueprints servant import-jdl app.jdl
```

[`samples/reference.jdl`](samples/reference.jdl) uses every supported feature.

Then, in the generated application:

```bash
npm run docker:db:up              # PostgreSQL on localhost:5432, or use your own
npm run backend:build             # cabal build all, with -Wall -Werror
npm run backend:test              # the hspec suite, needs PostgreSQL
npm run webapp:build              # builds the client into server/static
npm run backend:start             # http://localhost:8080, applies the migrations
```

Log in with `admin`/`admin` or `user`/`user`. These accounts exist with the
`dev` profile only, which is the default.

The generator writes `server/.env` with a signing key for development. The
file is ignored by git. On a fresh checkout create it yourself:

```bash
cp server/.env.example server/.env
echo "JWT_BASE64_SECRET=$(openssl rand -base64 64 | tr -d '\n')" >> server/.env
```

### Running it for others

Set `APP_PROFILES=prod` (the `Dockerfile` does) and give the backend:

- `JWT_BASE64_SECRET`, your own. Whoever knows it can sign a token for any
  user. `docker/app.yml` refuses to start without it.
- `INITIAL_ADMIN_PASSWORD`, once. Without the `dev` profile no account exists.
  This creates the user `admin` when there is no administrator yet.

Outside the `dev` profile account mails are not logged, and they are not
delivered either (see known gaps). Self registration and password reset
therefore do not complete there until mail delivery is added.

| Script                                            | What it does                                                         |
| ------------------------------------------------- | -------------------------------------------------------------------- |
| `npm run backend:start`                           | `cabal run` in `server/`                                             |
| `npm run backend:build`                           | `cabal build all`                                                    |
| `npm run backend:test`                            | `cabal test`                                                         |
| `npm run backend:format` / `backend:format:check` | Fourmolu on `app`, `src` and `test`                                  |
| `npm run backend:lint`                            | HLint                                                                |
| `npm run ci:backend:test`                         | format check, lint, build and test                                   |
| `npm start`                                       | the client dev server, proxying API calls to port 8080               |
| `npm run e2e`                                     | the stock Cypress suite against a running application                |
| `npm run app:up`                                  | builds and starts the application and PostgreSQL with Docker Compose |

`jhipster --blueprints servant ci-cd` writes a GitHub Actions workflow for the
application.

### Adding or changing entities

```bash
jhipster entity Invoice          # or edit the JDL and run import-jdl again
```

A new entity adds its modules, registers them through the needle comments in
`server/<baseName>.cabal`, `src/App/Api.hs`, `src/App/Model.hs`,
`test/Spec.hs` and `migrations/index.txt`, and adds new SQL files. A changed
entity gets an `..._updated_entity_<Entity>.sql` file with the difference.
Files that are already listed in `migrations/index.txt` are never written
again. `migrations/schema-state.json` is how the generator knows what its
migrations add up to; commit it with them.

Adding a required field to a table that already has rows needs a default
value. Edit the new migration file before you apply it.

## What is generated

```
package.json, src/main/webapp     the stock JHipster client
src/test/javascript/cypress       the stock Cypress suite
Dockerfile, docker/               image of the application, compose files
server/
  <baseName>.cabal, cabal.project, cabal.project.freeze
  .env.example                    every configuration variable, documented
  app/Main.hs
  src/JHipster/*.hs               library modules, the same for every application
  src/App/Api.hs                  the API as one Servant type
  src/App/Model.hs                Persistent schema, loads models/*.persistentmodels
  src/App/Enum/<Enum>.hs          one sum type per JDL enum
  src/App/Domain/<Entity>.hs      wire type, JSON instances, validation
  src/App/Repository/<Entity>.hs  Esqueleto queries
  src/App/Web/Rest/<Entity>.hs    Servant API type and handlers of the entity
  src/App/Service/...             with the service and dto options
  migrations/                     versioned SQL, applied at startup
  test/                           hspec: library specs and one integration spec per entity
```

Handlers run in `AppM`, a newtype over `ReaderT Env IO`. Errors are values of
one `AppError` type and are rendered as problem JSON in one place.
Configuration is one typed record read from environment variables at startup
(`JHipster.Config`); `server/.env` is read when present and the process
environment wins over it.

## Supported options

| Area                                                                         | Supported                                                                                       | Anything else                                      |
| ---------------------------------------------------------------------------- | ----------------------------------------------------------------------------------------------- | -------------------------------------------------- |
| Application type                                                             | monolith                                                                                        | stops generation                                   |
| Authentication                                                               | JWT, with the built-in User and Authority entities                                              | stops generation                                   |
| Database                                                                     | PostgreSQL for development and production                                                       | stops generation                                   |
| Cache, search engine, message broker, websocket, service discovery, reactive | none                                                                                            | stops generation                                   |
| Client                                                                       | Angular, React, Vue, or none                                                                    |                                                    |
| Languages (i18n)                                                             | all, the backend only sends message keys                                                        |                                                    |
| Test frameworks                                                              | Cypress                                                                                         | others are generated by JHipster and untested here |
| Entity `paginate`                                                            | `pagination`, `infinite-scroll`, none                                                           |                                                    |
| Entity `service`                                                             | none, `serviceClass`, `serviceImpl` (both write the same module)                                |                                                    |
| Entity `dto`                                                                 | none, `mapstruct`                                                                               |                                                    |
| Entity `filter`, `search`, `readOnly`, `embedded`                            |                                                                                                 | stops generation                                   |
| Entity ids                                                                   | generated `Long` named `id`                                                                     | stops generation                                   |
| Relationships                                                                | one-to-one, many-to-one, one-to-many, many-to-many, to the built-in `User`                      | the `id` option stops generation                   |
| Validations                                                                  | `required`, `unique`, `min`, `max`, `minlength`, `maxlength`, `pattern`, `minbytes`, `maxbytes` |                                                    |
| CI                                                                           | GitHub Actions                                                                                  | other providers stop generation                    |

A message for an option outside the scope names the option and its value:

```
generator-jhipster-servant does not support option authenticationType=oauth2. It only supports JWT authentication.
```

## Type mapping

| JDL type                       | Haskell type                                       | PostgreSQL column                                   | JSON                                                       |
| ------------------------------ | -------------------------------------------------- | --------------------------------------------------- | ---------------------------------------------------------- |
| `String`                       | `Text`                                             | `varchar(255)`, or `varchar(n)` with `maxlength(n)` | string                                                     |
| `Integer`                      | `Int32`                                            | `integer`                                           | number                                                     |
| `Long`                         | `Int64`                                            | `bigint`                                            | number                                                     |
| `BigDecimal`                   | `Scientific`                                       | `numeric(21,2)`                                     | number                                                     |
| `Float`                        | `Float`                                            | `real`                                              | number                                                     |
| `Double`                       | `Double`                                           | `double precision`                                  | number                                                     |
| `Boolean`                      | `Bool`                                             | `boolean`                                           | `true` or `false`                                          |
| `LocalDate`                    | `Day`                                              | `date`                                              | `"2024-02-29"`                                             |
| `Instant`                      | `UTCTime`                                          | `timestamptz`                                       | `"2024-02-29T10:11:12Z"`                                   |
| `ZonedDateTime`                | `UTCTime`                                          | `timestamptz`                                       | as `Instant`; offsets are accepted, the zone is not stored |
| `LocalTime`                    | `TimeOfDay`                                        | `time`                                              | `"13:14:15"`                                               |
| `Duration`                     | `Duration` (`JHipster.Types`, nanoseconds)         | `bigint`                                            | `"PT1H30M"`                                                |
| `UUID`                         | `UUID`                                             | `uuid`                                              | string                                                     |
| enum                           | a sum type in `App.Enum.<Name>`                    | `varchar(255)`                                      | the constant name                                          |
| `Blob`, `AnyBlob`, `ImageBlob` | `ByteString`, plus `Text` for `<field>ContentType` | `bytea`, `varchar(255)`                             | base64 string                                              |
| `TextBlob`                     | `Text`                                             | `text`                                              | string                                                     |

Every property is optional in the wire type of an entity (`Maybe`). The
validation step decides what is required and builds the Persistent record,
where required fields are not `Maybe`.

Relationships: the owning side stores `<relationship>_id bigint` with a
foreign key. A one-to-one adds a unique constraint. A many-to-many uses a join
table `rel_<entity>__<relationship>`.

## Known gaps

- Administration pages. Metrics, health, configuration, logs and API docs
  need Spring Boot actuator endpoints, so the admin UI is switched off
  (`withAdminUi` is forced to `false`). `/management/health` and
  `/management/info` exist. User management and, with Angular, authority
  management work.
- Mail. Activation and password reset mails are not sent. With the `dev`
  profile they are written to the backend log with their link. With any other
  profile only the fact is logged, so registration, password reset and the
  first login of users an administrator creates cannot complete there.
- No fake data is loaded in development.
- `pattern` rules run on PCRE, not on `java.util.regex`. The common syntax is
  the same. Java-only constructs such as `\p{javaLetter}` reject every value.
- An entity with a required relationship to itself cannot be created through
  the API, and its generated spec fails.
- A unique field of a type other than text, number or `UUID`, or a unique
  field that also has a `pattern`, gets a fixed sample value in the generated
  spec, so that spec fails on the second insert. Adjust the sample by hand.
- Deleting a row that other rows reference answers `500`, as the reference
  application does.
- Entities removed from the model keep their table and their modules. Remove
  them by hand and add a migration.
- The `Dockerfile` and `docker/app.yml` pass `docker build --check` and
  `docker compose config`, but the image was not built in the environment this
  blueprint was developed in, see `docs/plan.md`.
- Cypress 16.0.0, the version JHipster 9.4.0 installs, crashed with Chrome 158
  on a GitHub runner (`* is not a valid URL`, inside Cypress). The suite passes
  with the Chrome 153 of `cypress/included:16.0.0` and with Electron. The CI of
  this repository runs Cypress from that image, the workflow written for
  generated applications uses Electron. `npm run e2e` keeps the stock
  `--browser chrome`.
- The stock React client sends `0` for an empty optional number input, so an
  optional number with `min` above 0 cannot be saved empty from that client.

## Development

```bash
npm install
npm test                          # prettier, eslint, vitest
scripts/sample-test.sh angular    # or react, vue
```

`scripts/sample-test.sh` generates an application from
`samples/reference.jdl`, regenerates it to check that nothing changes, runs
Fourmolu and HLint, builds with `-Wall -Werror`, runs the hspec suite, builds
the client, starts the backend and runs the stock Cypress suite. It needs a
PostgreSQL it may use (`DATABASE_URL`) and the tools listed above. A fresh
application has no lockfile, so the script only lets npm install package
versions that are at least three days old (`NPM_MIN_RELEASE_AGE_DAYS`). The GitHub
Actions workflow runs it for the three clients on every push.

`scripts/record-contract.sh` is the probe that recorded the reference
contract. It runs against any backend generated from the reference JDL.

Layout of the blueprint:

| Generator          | Kind         | Purpose                                                                     |
| ------------------ | ------------ | --------------------------------------------------------------------------- |
| `server`           | replacement  | checks the scope, composes `servant-server`                                 |
| `server:bootstrap` | side by side | application defaults: no admin UI, client build directory, docker directory |
| `servant-server`   | own          | writes the backend, the entities and the migrations                         |
| `docker`           | side by side | adds the application to `docker/app.yml`                                    |
| `ci-cd:github`     | side by side | GitHub Actions workflow with GHC and Cabal                                  |
| `ci-cd:<other>`    | side by side | stops generation                                                            |

## License

Apache-2.0, the license of JHipster and its official blueprints. See [`LICENSE.txt`](LICENSE.txt).
