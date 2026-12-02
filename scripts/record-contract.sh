#!/usr/bin/env bash
# Probes a running JHipster backend generated from samples/reference.jdl and
# prints every request with its status line, selected headers and body.
# Usage: scripts/record-contract.sh [base-url] > contract.txt
set -uo pipefail

BASE="${1:-http://localhost:8080}"
TOKEN=""

fetch() {
  curl -s "$BASE$1" -H "Authorization: Bearer $TOKEN" | jq -r "$2"
}

call() {
  local method="$1" path="$2" body="${3:-}" ctype="${4:-application/json}"
  local args=(-s -i -X "$method" "$BASE$path" -H "Accept: application/json, text/plain, */*")
  [ -n "$TOKEN" ] && args+=(-H "Authorization: Bearer $TOKEN")
  [ -n "$body" ] && args+=(-H "Content-Type: $ctype" --data-binary "$body")
  echo "### $method $path"
  [ -n "$body" ] && echo ">>> ($ctype) $body"
  curl "${args[@]}" | tr -d '\r' |
    grep -viE '^(date|x-content-type-options|x-xss-protection|cache-control|pragma|expires|x-frame-options|content-security-policy|referrer-policy|permissions-policy|vary|transfer-encoding|connection|keep-alive|content-length|strict-transport-security):'
  echo
  echo
}

login() {
  TOKEN=$(curl -s -X POST "$BASE/api/authenticate" -H 'Content-Type: application/json' \
    -d "{\"username\":\"$1\",\"password\":\"$2\"}" | jq -r .id_token)
}

echo "## Management"
call GET /management/health
call GET /management/health/liveness
call GET /management/health/readiness
call GET /management/info

echo "## Anonymous access"
call GET /api/account
call GET /api/authenticate
call GET /api/departments
call GET /api/admin/users
call GET /api/does-not-exist
call GET /does-not-exist

echo "## Authenticate"
call POST /api/authenticate '{"username":"admin","password":"admin","rememberMe":true}'
call POST /api/authenticate '{"username":"admin","password":"wrong"}'
call POST /api/authenticate '{"username":"","password":""}'
call POST /api/authenticate '{"username":"admin"}'
call POST /api/authenticate 'not json'

echo "## Register and activate"
call POST /api/register '{"login":"contract","email":"contract@example.com","password":"password1","langKey":"en"}'
call POST /api/register '{"login":"contract","email":"other@example.com","password":"password1","langKey":"en"}'
call POST /api/register '{"login":"contract2","email":"contract@example.com","password":"password1","langKey":"en"}'
call POST /api/register '{"login":"admin","email":"admin2@example.com","password":"password1","langKey":"en"}'
call POST /api/register '{"login":"bad login!","email":"not-an-email","password":"password1","langKey":"en"}'
call POST /api/register '{"login":"shortpw","email":"shortpw@example.com","password":"abc","langKey":"en"}'
call GET '/api/activate?key=does-not-exist'
call GET '/api/activate'
call POST /api/authenticate '{"username":"contract","password":"password1"}'

echo "## Account as user"
login user user
call GET /api/account
call GET /api/authenticate
call POST /api/account '{"login":"user","firstName":"User","lastName":"Changed","email":"user@localhost","langKey":"en","imageUrl":""}'
call POST /api/account '{"login":"user","firstName":"User","lastName":"User","email":"admin@localhost","langKey":"en"}'
call POST /api/account '{"login":"user","firstName":"User","lastName":"User","email":"bad","langKey":"en"}'
call POST /api/account/change-password '{"currentPassword":"wrong","newPassword":"newpassword"}'
call POST /api/account/change-password '{"currentPassword":"user","newPassword":"abc"}'
call POST /api/account/change-password '{"currentPassword":"user","newPassword":"user"}'
call POST /api/account/reset-password/init 'user@localhost' 'text/plain'
call POST /api/account/reset-password/init 'nobody@example.com' 'text/plain'
call POST /api/account/reset-password/finish '{"key":"wrong-key","newPassword":"newpassword"}'
call POST /api/account/reset-password/finish '{"key":"wrong-key","newPassword":"abc"}'
call GET /api/admin/users
call GET /api/users
call GET '/api/users?page=0&size=1&sort=login,desc'
call GET /api/authorities
call GET /management/info
call GET /management/health

echo "## User management as admin"
login admin admin
call GET /api/account
call GET /management/health
call GET '/api/admin/users?page=0&size=2&sort=id,asc'
call GET '/api/admin/users?page=1&size=2&sort=login,desc'
call GET '/api/admin/users?sort=nonexistent,asc'
call GET '/api/admin/users?sort=password,asc'
call GET /api/admin/users/admin
call GET /api/admin/users/nobody
call POST /api/admin/users '{"login":"managed","firstName":"Man","lastName":"Aged","email":"managed@example.com","activated":true,"langKey":"en","authorities":["ROLE_USER"]}'
call POST /api/admin/users '{"login":"managed","email":"managed2@example.com","activated":true,"langKey":"en","authorities":["ROLE_USER"]}'
call POST /api/admin/users '{"login":"managed3","email":"managed@example.com","activated":true,"langKey":"en","authorities":["ROLE_USER"]}'
call POST /api/admin/users '{"id":99,"login":"managed4","email":"managed4@example.com"}'
call POST /api/admin/users '{"login":"Bad Login","email":"x"}'
MANAGED_ID=$(fetch /api/admin/users/managed .id)
call PUT /api/admin/users "{\"id\":$MANAGED_ID,\"login\":\"managed\",\"firstName\":\"Changed\",\"lastName\":\"Aged\",\"email\":\"managed@example.com\",\"activated\":false,\"langKey\":\"sv\",\"authorities\":[\"ROLE_USER\",\"ROLE_ADMIN\"]}"
call PUT /api/admin/users "{\"id\":$MANAGED_ID,\"login\":\"admin\",\"email\":\"managed@example.com\",\"activated\":true,\"langKey\":\"en\",\"authorities\":[\"ROLE_USER\"]}"
call PUT /api/admin/users '{"id":999999,"login":"ghost","email":"ghost@example.com","activated":true,"langKey":"en","authorities":[]}'
call DELETE /api/admin/users/managed
call DELETE /api/admin/users/nobody
call GET /api/authorities
call GET /api/authorities/ROLE_ADMIN
call POST /api/authorities '{"name":"ROLE_CONTRACT"}'
call DELETE /api/authorities/ROLE_CONTRACT
call DELETE /api/admin/users/contract

echo "## Entity without pagination: Department"
call POST /api/departments '{"name":"Contract Dept","description":"first"}'
DEPT_ID=$(fetch /api/departments 'map(select(.name == "Contract Dept")) | last | .id')
call POST /api/departments '{"name":"Contract Dept","description":"duplicate"}'
call POST /api/departments '{"id":1,"name":"With id"}'
call POST /api/departments '{"description":"missing name"}'
call POST /api/departments '{"name":"xxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxx"}'
call POST /api/departments '{"name":'
call POST /api/departments '{"name":42}'
call POST /api/departments '{"name":{"a":1}}'
call POST /api/departments 'name=x' 'application/x-www-form-urlencoded'
call GET "/api/departments/$DEPT_ID"
call GET /api/departments/999999
call GET /api/departments/abc
call PUT "/api/departments/$DEPT_ID" "{\"id\":$DEPT_ID,\"name\":\"Contract Dept\",\"description\":\"updated\"}"
call PUT "/api/departments/$DEPT_ID" '{"name":"no id"}'
call PUT "/api/departments/$DEPT_ID" '{"id":999999,"name":"mismatch"}'
call PUT /api/departments/999999 '{"id":999999,"name":"not found"}'
call PATCH "/api/departments/$DEPT_ID" "{\"id\":$DEPT_ID,\"description\":\"patched\"}" 'application/merge-patch+json'
call PATCH "/api/departments/$DEPT_ID" "{\"id\":$DEPT_ID,\"description\":null}" 'application/merge-patch+json'
call PATCH "/api/departments/$DEPT_ID" "{\"id\":$DEPT_ID,\"description\":\"json patched\"}"
call PATCH /api/departments/999999 '{"id":999999,"description":"x"}' 'application/merge-patch+json'
call GET '/api/departments?sort=name,desc' | head -c 1500
echo
call GET '/api/departments?page=0&size=2' | head -c 1500
echo

echo "## Paginated entity with relationships: Employee"
call POST /api/employees "{\"firstName\":\"Ada\",\"lastName\":\"Contract\",\"email\":\"ada@example.com\",\"hireDate\":\"2024-01-02T03:04:05.678Z\",\"salary\":1234.56,\"department\":{\"id\":$DEPT_ID}}"
EMP_ID=$(fetch '/api/employees?size=1&sort=id,desc' '.[0].id')
call GET "/api/employees/$EMP_ID"
call POST /api/employees '{"firstName":"No","lastName":"Dept"}'
call POST /api/employees '{"firstName":"Bad","lastName":"Dept","department":{"id":999999}}'
call POST /api/employees "{\"firstName\":\"Bad\",\"lastName\":\"Email\",\"email\":\"nope\",\"salary\":-1,\"department\":{\"id\":$DEPT_ID}}"
call POST /api/employees "{\"firstName\":\"Bad\",\"lastName\":\"Date\",\"hireDate\":\"yesterday\",\"department\":{\"id\":$DEPT_ID}}"
call POST /api/projects '{"title":"Contract Project","language":"HASKELL"}'
PROJ_ID=$(fetch /api/projects 'map(select(.title == "Contract Project")) | last | .id')
call POST /api/projects '{"title":"Bad enum","language":"KLINGON"}'
call POST /api/projects '{"title":"x"}'
call POST /api/passports '{"number":"CONTRACT-1","issuedOn":"2020-02-29"}'
PASS_ID=$(fetch /api/passports 'map(select(.number == "CONTRACT-1")) | last | .id')
call PUT "/api/employees/$EMP_ID" "{\"id\":$EMP_ID,\"firstName\":\"Ada\",\"lastName\":\"Contract\",\"department\":{\"id\":$DEPT_ID},\"passport\":{\"id\":$PASS_ID},\"manager\":{\"id\":1},\"projects\":[{\"id\":$PROJ_ID}]}"
call GET "/api/employees/$EMP_ID"
call GET "/api/projects/$PROJ_ID"
call GET "/api/passports/$PASS_ID"
call GET "/api/departments/$DEPT_ID"
call PATCH "/api/employees/$EMP_ID" "{\"id\":$EMP_ID,\"firstName\":\"Patched\"}" 'application/merge-patch+json'
call GET '/api/employees?page=0&size=2&sort=id,asc'
call GET '/api/employees?page=1&size=2&sort=lastName,desc&sort=id'
call GET '/api/employees?page=0&size=2&eagerload=false'
call GET '/api/employees?page=9999&size=2'
call GET '/api/employees?page=-1&size=2'
call GET '/api/employees?page=abc&size=xyz' | head -c 800
echo
call GET '/api/employees?size=0' | head -c 800
echo
call GET '/api/employees?size=5000' | grep -iE '^(HTTP|x-total|link)'
call GET '/api/employees?sort=nonexistent,asc'
call GET '/api/employees?sort=department.name,asc&size=2'
call GET '/api/employees?sort=lastName,sideways&size=2'
call GET '/api/employees' | grep -iE '^(HTTP|x-total|link)'
call GET '/api/employees?filter=passport-is-null' | head -c 300
echo
call GET '/api/passports?filter=employee-is-null' | head -c 600
echo
call DELETE "/api/departments/$DEPT_ID"
call DELETE "/api/employees/$EMP_ID"
call DELETE "/api/employees/$EMP_ID"
call DELETE /api/employees/999999
call DELETE "/api/departments/$DEPT_ID"
call DELETE "/api/projects/$PROJ_ID"
call DELETE "/api/passports/$PASS_ID"

echo "## Every field type: FieldSample"
call POST /api/field-samples '{"stringField":"text","integerField":42,"longField":9007199254740993,"bigDecimalField":1234567890123456.78,"floatField":1.5,"doubleField":2.25,"booleanField":true,"localDateField":"2024-02-29","zonedDateTimeField":"2024-02-29T10:11:12+02:00","instantField":"2024-02-29T10:11:12.123456Z","durationField":"PT1H30M","localTimeField":"13:14:15","uuidField":"123e4567-e89b-12d3-a456-426614174000","enumField":"HASKELL","blobField":"aGVsbG8=","blobFieldContentType":"text/plain","anyBlobField":"aGVsbG8=","anyBlobFieldContentType":"application/octet-stream","imageBlobField":"iVBORw0KGgo=","imageBlobFieldContentType":"image/png","textBlobField":"long text"}'
FS_ID=$(fetch /api/field-samples 'map(select(.stringField == "text")) | last | .id')
call GET "/api/field-samples/$FS_ID"
call POST /api/field-samples '{}'
call POST /api/field-samples '{"integerField":"x"}'
call POST /api/field-samples '{"integerField":1.5}'
call POST /api/field-samples '{"integerField":99999999999}'
call POST /api/field-samples '{"localDateField":"2024-02-30"}'
call POST /api/field-samples '{"uuidField":"nope"}'
call POST /api/field-samples '{"durationField":"90 minutes"}'
call POST /api/field-samples '{"durationField":5400}'
call POST /api/field-samples '{"localTimeField":"25:00"}'
call POST /api/field-samples '{"blobField":"!!!not base64!!!","blobFieldContentType":"text/plain"}'
call POST /api/field-samples '{"booleanField":"yes"}'
call POST /api/field-samples '{"instantField":"2024-02-29T10:11:12+02:00","zonedDateTimeField":"2024-02-29T10:11:12Z","localTimeField":"01:02","durationField":"P1DT0.5S","doubleField":1e3}'
call DELETE "/api/field-samples/$FS_ID"

echo "## Validation rules: ValidatedSample (infinite scroll)"
VALID='"requiredString":"r","uniqueCode":"CONTRACT","boundedString":"abcd","patternString":"Hello","boundedInteger":50,"boundedLong":500,"boundedDecimal":10.5,"boundedFloat":5,"boundedDouble":0.5,"requiredEnum":"ENGLISH","requiredDate":"2024-01-01","requiredInstant":"2024-01-01T00:00:00Z","boundedBlob":"aGVsbG8=","boundedBlobContentType":"text/plain"'
call POST /api/validated-samples "{$VALID}"
VS_ID=$(fetch '/api/validated-samples?size=1&sort=id,desc' '.[0].id')
call POST /api/validated-samples "{$VALID}"
call POST /api/validated-samples '{}'
call POST /api/validated-samples '{"requiredString":"r","uniqueCode":"C2","boundedString":"ab","patternString":"hello","boundedInteger":-1,"boundedLong":1001,"boundedDecimal":-1,"boundedFloat":11,"boundedDouble":2,"requiredEnum":"ENGLISH","requiredDate":"2024-01-01","requiredInstant":"2024-01-01T00:00:00Z","boundedBlob":"","boundedBlobContentType":"text/plain"}'
call POST /api/validated-samples '{"requiredString":"r","uniqueCode":"C3","boundedString":"abcdefghijklmnop","boundedDouble":0.5,"requiredEnum":"ENGLISH","requiredDate":"2024-01-01","requiredInstant":"2024-01-01T00:00:00Z"}'
call PUT "/api/validated-samples/$VS_ID" "{\"id\":$VS_ID,\"requiredString\":\"\"}"
call PATCH "/api/validated-samples/$VS_ID" "{\"id\":$VS_ID,\"boundedInteger\":1000}" 'application/merge-patch+json'
call PATCH "/api/validated-samples/$VS_ID" "{\"id\":$VS_ID,\"requiredString\":null}" 'application/merge-patch+json'
call GET '/api/validated-samples?page=0&size=2&sort=id,desc'
call DELETE "/api/validated-samples/$VS_ID"

echo "## DTO and service: Task"
call POST /api/tasks '{"title":"Contract task","status":"OPEN","dueDate":"2025-12-24","estimate":3,"assignee":{"id":1}}'
TASK_ID=$(fetch '/api/tasks?size=1&sort=id,desc' '.[0].id')
call GET "/api/tasks/$TASK_ID"
call POST /api/tasks "{\"title\":\"Child\",\"status\":\"DONE\",\"parent\":{\"id\":$TASK_ID},\"assignee\":{\"id\":2,\"login\":\"ignored\"}}"
call POST /api/tasks '{"title":"Bad user","status":"OPEN","assignee":{"id":999999}}'
call POST /api/tasks '{"title":"","status":"NOPE","estimate":-1}'
call POST /api/tasks '{"status":"OPEN","estimate":-1}'
call PUT "/api/tasks/$TASK_ID" "{\"id\":$TASK_ID,\"title\":\"Contract task\",\"status\":\"IN_PROGRESS\"}"
call PATCH "/api/tasks/$TASK_ID" "{\"id\":$TASK_ID,\"estimate\":8}" 'application/merge-patch+json'
call GET '/api/tasks?page=0&size=2&sort=id,desc'
call GET '/api/tasks?sort=assignee.login,asc&size=1'

echo "## Authorization"
login user user
call GET "/api/tasks/$TASK_ID" | head -3
call DELETE "/api/tasks/$TASK_ID" | head -3
call POST /api/admin/users '{"login":"nope","email":"nope@example.com"}'
call DELETE /api/admin/users/admin
call POST /api/authorities '{"name":"ROLE_X"}'
TOKEN="not-a-token"
call GET /api/account
call GET /api/departments
TOKEN=""
call OPTIONS /api/departments
call GET /
