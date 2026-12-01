# HTTP contract of the reference application

This is the specification the generated Servant backend is held to. It was
recorded from a stock JHipster 9.4.0 Spring Boot 4.1.1 application generated
from [`samples/reference.jdl`](../samples/reference.jdl), running with the
`dev` profile against PostgreSQL 16.

- Recording script: [`scripts/record-contract.sh`](../scripts/record-contract.sh)
- Raw recording, long strings and lists truncated:
  [`api-contract-recording.txt`](api-contract-recording.txt)

`refapp` in header names and alert keys is the application `baseName`.
Where the reference behaviour looks like a bug, it is recorded here as observed
and the decision to follow it or not is in [`deviations.md`](deviations.md).

## 1. Conventions

### 1.1 Authentication

- `POST /api/authenticate` returns a JWT signed with HS512. Claims:
  `sub` (login), `auth` (authorities joined by one space), `userId`, `iat`,
  `exp`. Lifetime is 24 hours, or 30 days with `"rememberMe": true`.
- Clients send `Authorization: Bearer <token>`.
- Without a token, or with a malformed or expired one, every `/api/**` route
  except the public ones answers `401` with an empty body.
- Public routes: `POST /api/authenticate`, `GET /api/authenticate`,
  `POST /api/register`, `GET /api/activate`,
  `POST /api/account/reset-password/init`,
  `POST /api/account/reset-password/finish`, `GET /management/health` (and
  sub paths), `GET /management/info`.
- `/api/admin/**` needs `ROLE_ADMIN`: `403`, empty body. `/api/authorities/**`
  needs `ROLE_ADMIN`: `403` with a problem body (`error.http.403`).
- Unknown paths under `/api/` answer `401` when anonymous and `404` problem
  JSON when authenticated. Every other unknown path serves the client's
  `index.html` with `200`.

### 1.2 Problem JSON

Errors use `Content-Type: application/problem+json`:

```json
{
  "type": "https://www.jhipster.tech/problem/problem-with-message",
  "title": "Bad Request",
  "status": 400,
  "detail": "free text, not shown by the clients",
  "instance": "/api/departments",
  "path": "/api/departments",
  "message": "error.idexists",
  "params": "department"
}
```

`message` is the i18n key the clients translate. `params` is the entity name
(`entityName`, lower camel case) or `userManagement`.

| Situation                                                                                                        | Status | `type` suffix          | `title`                            | `message`           | Extra                                                                |
| ---------------------------------------------------------------------------------------------------------------- | ------ | ---------------------- | ---------------------------------- | ------------------- | -------------------------------------------------------------------- |
| Bean validation failure                                                                                          | 400    | `constraint-violation` | `Method argument not valid`        | `error.validation`  | `fieldErrors`                                                        |
| Unreadable body: bad JSON, wrong JSON type, unknown enum value, bad date, bad UUID, bad base64, integer overflow | 400    | none                   | `Bad Request`                      | none                | `detail` is `Failed to read request`; no `type`, `message` or `path` |
| Path id is not a number                                                                                          | 400    | none                   | `Bad Request`                      | none                | `detail` is `Failed to convert 'id' with value: 'abc'`               |
| Missing required query parameter                                                                                 | 400    | `problem-with-message` | `Bad Request`                      | `error.http.400`    |                                                                      |
| `POST` with an `id`                                                                                              | 400    | `problem-with-message` | `Bad Request`                      | `error.idexists`    | `params`                                                             |
| `PUT`/`PATCH` without body `id`                                                                                  | 400    | `problem-with-message` | `Bad Request`                      | `error.idnull`      | `params`                                                             |
| `PUT`/`PATCH` body `id` differs from path                                                                        | 400    | `problem-with-message` | `Bad Request`                      | `error.idinvalid`   | `params`                                                             |
| `PUT`/`PATCH` of a missing row                                                                                   | 400    | `problem-with-message` | `Bad Request`                      | `error.idnotfound`  | `params`                                                             |
| Login taken                                                                                                      | 400    | `login-already-used`   | `Bad Request`                      | `error.userexists`  | `params: userManagement`                                             |
| Email taken                                                                                                      | 400    | `email-already-used`   | `Bad Request`                      | `error.emailexists` | `params: userManagement`                                             |
| Wrong current password, or new password shorter than 4 or longer than 100                                        | 400    | `invalid-password`     | `Bad Request`                      | `error.http.400`    |                                                                      |
| Unknown activation or reset key                                                                                  | 400    | `problem-with-message` | `Account resource request invalid` | `error.http.400`    |                                                                      |
| Bad credentials                                                                                                  | 401    | `problem-with-message` | `Unauthorized`                     | `error.http.401`    | `detail: Bad credentials`                                            |
| Authority check failed inside a handler                                                                          | 403    | `problem-with-message` | `Forbidden`                        | `error.http.403`    | `detail: Access Denied`                                              |
| `GET` of a missing row                                                                                           | 404    | `problem-with-message` | `Not Found`                        | `error.http.404`    |                                                                      |
| Unsupported request content type                                                                                 | 415    | `problem-with-message` | `Unsupported Media Type`           | `error.http.415`    |                                                                      |
| Unique or foreign key violation, login of a user that is not activated, unknown sort property                    | 500    | `problem-with-message` | `Internal Server Error`            | `error.http.500`    |                                                                      |

`fieldErrors` is a list of
`{"objectName": "<entityName>", "field": "<field>", "message": "<text>"}`.
`objectName` is `loginVM`, `managedUserVM` or `adminUser` on the account and
user routes. Messages are the Hibernate Validator defaults:

| Rule                    | Message                                                                       |
| ----------------------- | ----------------------------------------------------------------------------- |
| `required`              | `must not be null`                                                            |
| `minlength`/`maxlength` | `size must be between {min} and {max}` (missing bound is `0` or `2147483647`) |
| `min`                   | `must be greater than or equal to {n}`                                        |
| `max`                   | `must be less than or equal to {n}`                                           |
| `pattern`               | `must match "{regex}"`                                                        |
| `minbytes`/`maxbytes`   | `size must be between {min} and {max}`                                        |
| email                   | `must be a well-formed email address`                                         |

Validation runs on `POST` and `PUT` bodies. `unique` is not validated; it is a
database constraint and a violation answers `500`.

### 1.3 Alert headers

Successful writes on entities and users carry:

```
X-refappApp-alert: refappApp.department.created
X-refappApp-params: 1051
```

The header prefix is `X-<baseName>App-`. The alert key is
`<baseName>App.<entityTranslationKey>.<created|updated|deleted>`, the params
value is the id. User management uses `userManagement.<created|updated|deleted>`
with the login as params. Authorities use `refappApp.adminAuthority.*` with
the name.

### 1.4 Pagination and sorting

Entities with `paginate` (and `/api/users`, `/api/admin/users`) accept:

- `page`, zero based, default `0`. Negative or non numeric values fall back
  to `0`.
- `size`, default `20`, capped at `2000`. `0`, negative or non numeric values
  fall back to `20`.
- `sort=<property>[,asc|desc]`, repeatable. Direction defaults to `asc`.
  `sort=<relationship>.<property>` sorts by a many-to-one or one-to-one target.
- `eagerload` (boolean, default `true`) on entities with an owned
  many-to-many: when `false`, the many-to-many list is `null` in the page.

Response headers:

```
X-Total-Count: 31
Link: <http://localhost:8080/api/employees?sort=id%2Casc&page=1&size=2>; rel="next",<http://localhost:8080/api/employees?sort=id%2Casc&page=0&size=2>; rel="prev",<http://localhost:8080/api/employees?sort=id%2Casc&page=15&size=2>; rel="last",<http://localhost:8080/api/employees?sort=id%2Casc&page=0&size=2>; rel="first"
```

- Order of relations: `next` (if any), `prev` (if any), `last`, `first`.
- URLs are absolute. Other query parameters come first, percent encoded
  (`,` becomes `%2C`), then `page` and `size`.
- `last` is `max(totalPages - 1, 0)`. A page past the end returns `[]`, `200`,
  with `prev` pointing at `page - 1`.
- Entities without `paginate` return the whole list, without either header,
  and ignore `page` and `size`. `sort` is not supported there.
- `GET /api/users` only allows sorting by `id`, `login`, `firstName`,
  `lastName`, `email`, `activated`, `langKey`; `/api/admin/users` adds
  `createdBy`, `createdDate`, `lastModifiedBy`, `lastModifiedDate`. Anything
  else is `400` with an empty body.

### 1.5 JSON encoding of field types

| JDL type                       | JSON                                     | Notes                                                                                             |
| ------------------------------ | ---------------------------------------- | ------------------------------------------------------------------------------------------------- |
| `String`, `TextBlob`           | string                                   | A JSON number is accepted and stringified                                                         |
| `Integer`, `Long`              | number                                   | `Long` keeps full 64 bit precision. Out of range is unreadable (400)                              |
| `Float`, `Double`              | number                                   | Whole values serialise with `.0`                                                                  |
| `BigDecimal`                   | number                                   | Column is `numeric(21,2)`                                                                         |
| `Boolean`                      | `true`/`false`                           |                                                                                                   |
| `LocalDate`                    | `"2024-02-29"`                           |                                                                                                   |
| `Instant`                      | `"2024-02-29T10:11:12.123456Z"`          | Offsets accepted on input, output is UTC with `Z`, fraction only when non zero                    |
| `ZonedDateTime`                | same as `Instant`                        | The zone is not stored, output is UTC                                                             |
| `LocalTime`                    | `"13:14:15"`                             | `"01:02"` accepted, output always has seconds                                                     |
| `Duration`                     | `"PT1H30M"`                              | ISO-8601. Output is normalised (`P1DT0.5S` becomes `PT24H0.5S`). A JSON number is read as seconds |
| `UUID`                         | `"123e4567-e89b-12d3-a456-426614174000"` |                                                                                                   |
| enum                           | `"HASKELL"`                              | The constant name                                                                                 |
| `Blob`, `AnyBlob`, `ImageBlob` | base64 string                            | Plus a sibling `<field>ContentType` string                                                        |

Absent and `null` properties are the same on input. Every field is present in
output; unset ones are `null`.

## 2. Management

| Route                              | Auth | Response                                                                                                                                                                                                                                                   |
| ---------------------------------- | ---- | ---------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| `GET /management/health`           | none | `200 {"status":"UP","groups":["liveness","readiness"]}`. With `ROLE_ADMIN` a `components` object is added, with at least `db`, `ping`, `livenessState`, `readinessState`, each `{"status":"UP", ...}`. `503` and `"DOWN"` when the database is unreachable |
| `GET /management/health/liveness`  | none | `200 {"status":"UP"}`                                                                                                                                                                                                                                      |
| `GET /management/health/readiness` | none | `200 {"status":"UP"}`                                                                                                                                                                                                                                      |
| `GET /management/info`             | none | `200 {"activeProfiles":["dev","api-docs"],"display-ribbon-on-profiles":"dev","build":{...},"git":{}}`. The clients read `activeProfiles` and `display-ribbon-on-profiles`                                                                                  |

## 3. Account

| Route                                     | Request                                                                                                                                        | Success                                                                                                                                                                    | Failures                                                                         |
| ----------------------------------------- | ---------------------------------------------------------------------------------------------------------------------------------------------- | -------------------------------------------------------------------------------------------------------------------------------------------------------------------------- | -------------------------------------------------------------------------------- |
| `POST /api/authenticate`                  | `{"username","password","rememberMe"?}`; username 1 to 254 chars, password 4 to 100. The username may be a login or an email, case insensitive | `200 {"id_token":"<jwt>"}` and header `Authorization: Bearer <jwt>`                                                                                                        | `400` validation (`loginVM`), `401` bad credentials, `500` user not activated    |
| `GET /api/authenticate`                   |                                                                                                                                                | `204` with a valid token                                                                                                                                                   | `401` otherwise                                                                  |
| `GET /api/account`                        |                                                                                                                                                | `200` admin user JSON (section 4)                                                                                                                                          | `401`                                                                            |
| `POST /api/account`                       | `{"firstName","lastName","email","langKey","imageUrl"}`, `login` ignored                                                                       | `200`, empty body                                                                                                                                                          | `400` validation (`adminUser`), `400` email taken                                |
| `POST /api/account/change-password`       | `{"currentPassword","newPassword"}`                                                                                                            | `200`, empty body                                                                                                                                                          | `400` `invalid-password`                                                         |
| `POST /api/register`                      | `{"login","email","password","langKey", "firstName"?, "lastName"?}`                                                                            | `201`, empty body. The user is created inactive with `ROLE_USER` and an activation key. An existing user with the same login or email that was never activated is replaced | `400` validation (`managedUserVM`), login taken, email taken, `invalid-password` |
| `GET /api/activate?key=`                  |                                                                                                                                                | `200`, empty body                                                                                                                                                          | `400` unknown key, `400` missing key                                             |
| `POST /api/account/reset-password/init`   | body is the email as `text/plain`                                                                                                              | `200`, empty body, also when the email is unknown                                                                                                                          |                                                                                  |
| `POST /api/account/reset-password/finish` | `{"key","newPassword"}`                                                                                                                        | `200`, empty body                                                                                                                                                          | `400` `invalid-password`, `400` unknown key. Keys expire after 24 hours          |

Login pattern:
`^(?>[a-zA-Z0-9!$&*+=?^_`{|}~.-]+@[a-zA-Z0-9-]+(?:\.[a-zA-Z0-9-]+)*)|(?>[_.@A-Za-z0-9-]+)$`,
1 to 50 chars. Email: 5 to 254 chars, well formed. `firstName`, `lastName`:
up to 50. `langKey`: 2 to 10. `imageUrl`: up to 256.

Seeded users: `admin`/`admin` (`ROLE_ADMIN`, `ROLE_USER`), `user`/`user`
(`ROLE_USER`). Seeded authorities: `ROLE_ADMIN`, `ROLE_USER`.

## 4. Users and authorities

Admin user JSON:

```json
{
  "id": 1,
  "login": "admin",
  "firstName": "Administrator",
  "lastName": "Administrator",
  "email": "admin@localhost",
  "imageUrl": "",
  "activated": true,
  "langKey": "en",
  "createdBy": "system",
  "createdDate": null,
  "lastModifiedBy": "system",
  "lastModifiedDate": null,
  "authorities": ["ROLE_USER", "ROLE_ADMIN"]
}
```

| Route                             | Auth     | Success                                                                                                                                                   | Failures                                                     |
| --------------------------------- | -------- | --------------------------------------------------------------------------------------------------------------------------------------------------------- | ------------------------------------------------------------ |
| `GET /api/users`                  | any user | `200 [{"id":1,"login":"admin"}]`, paginated, activated users only                                                                                         |                                                              |
| `GET /api/admin/users`            | admin    | `200` list of admin user JSON, paginated                                                                                                                  | `400` empty body on a sort property outside the allowed list |
| `GET /api/admin/users/{login}`    | admin    | `200` admin user JSON                                                                                                                                     | `404`                                                        |
| `POST /api/admin/users`           | admin    | `201`, `Location: /api/admin/users/{login}`, alert `userManagement.created`, body is the created user. The login is lower cased, a random password is set | `400` `error.idexists`, login taken, email taken, validation |
| `PUT /api/admin/users`            | admin    | `200`, alert `userManagement.updated`, admin user JSON                                                                                                    | `400` login or email taken by another user, `404` unknown id |
| `DELETE /api/admin/users/{login}` | admin    | `204`, alert `userManagement.deleted`, also when the login does not exist                                                                                 |                                                              |
| `GET /api/authorities`            | admin    | `200 [{"name":"ROLE_ADMIN"},{"name":"ROLE_USER"}]`                                                                                                        | `403` problem                                                |
| `GET /api/authorities/{name}`     | admin    | `200 {"name":"ROLE_ADMIN"}`                                                                                                                               | `404`                                                        |
| `POST /api/authorities`           | admin    | `201`, `Location`, alert `refappApp.adminAuthority.created`                                                                                               |                                                              |
| `DELETE /api/authorities/{name}`  | admin    | `204`, alert `refappApp.adminAuthority.deleted`                                                                                                           |                                                              |

## 5. Entities

For an entity with API name `departments` (`entityApiUrl`) every route needs
a valid token; any authenticated user may call all of them.

| Route                          | Success                                                                                                                                                                                                           | Failures                                                                               |
| ------------------------------ | ----------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- | -------------------------------------------------------------------------------------- |
| `POST /api/departments`        | `201`, `Location: /api/departments/{id}`, alert `created`, body is the saved entity                                                                                                                               | `400` `error.idexists`, validation, unreadable body; `415`; `500` constraint violation |
| `PUT /api/departments/{id}`    | `200`, alert `updated`, saved entity. Replaces every field and owned relationship                                                                                                                                 | `400` `error.idnull`, `error.idinvalid`, `error.idnotfound`, validation                |
| `PATCH /api/departments/{id}`  | `200`, alert `updated`, saved entity. `Content-Type` `application/merge-patch+json` or `application/json`. Only properties that are present and not `null` are written, so a field cannot be cleared with `PATCH` | `400` as for `PUT`, without body validation                                            |
| `GET /api/departments`         | `200` JSON array. See 1.4                                                                                                                                                                                         |                                                                                        |
| `GET /api/departments/{id}`    | `200` entity                                                                                                                                                                                                      | `404`; `400` non numeric id                                                            |
| `DELETE /api/departments/{id}` | `204`, alert `deleted`, also when the row does not exist                                                                                                                                                          | `500` when other rows still reference it                                               |

Ids are `Long`, allocated by the database.

### 5.1 Relationships in JSON

Input: a relationship is set by `{"id": n}`; other properties of the nested
object are ignored. A to-many side is a list of such objects.

Output of `GET /api/employees/{id}` from the reference:

```json
{
  "id": 1103,
  "firstName": "Ada",
  "lastName": "Contract",
  "email": null,
  "hireDate": null,
  "salary": null,
  "department": { "id": 1054, "name": "Contract Dept", "description": "json patched" },
  "manager": { "id": 1, "firstName": "Nasir", "lastName": "Goodwin", "email": "...", "hireDate": "...", "salary": 32449.19 },
  "passport": { "id": 1202, "number": "CONTRACT-1", "issuedOn": "2020-02-29" },
  "projects": [{ "id": 1152, "title": "Contract Project", "language": "HASKELL" }]
}
```

- Owning sides (many-to-one, the owner of a one-to-one, the owner of a
  many-to-many) nest the related entity with its own fields and without its
  relationships.
- The reference returns only `{"id": n}` for nested objects in the response to
  the write itself, and the full nested object on the following read.
- Inverse sides (`Department.employees`, `Project.members`) are `null` or `[]`
  and carry no data. The inverse of a one-to-one (`Passport.employee`) nests
  the owner.
- A required relationship that is missing is a validation error on the
  relationship name with `must not be null`.
- A relationship to an id that does not exist is a foreign key violation:
  `500`.
- Relationships to the built-in `User` nest `{"id", "login"}`.
- With `dto mapstruct` (entity `Task`) nested objects are reduced to `id` plus
  the display field named in the JDL: `{"id": 1, "login": "admin"}`,
  `{"id": 1354, "title": "Contract task"}`. Every other route behaves the same
  with or without DTO and service.

### 5.2 Observed reference defects

- `GET /api/field-samples` answers `500` because the entity has `Blob`
  columns read outside a transaction.
- An entity that references itself directly (`manager` set to its own id)
  answers `500` on every read.
- `PATCH` with a value that breaks a validation rule answers `500`.
