#!/usr/bin/env bash
# Generates an application from samples/reference.jdl with this blueprint,
# then builds it, runs its hspec suite, starts it and runs the stock JHipster
# Cypress suite against it.
#
# Usage: scripts/sample-test.sh [angular|react|vue]
#
# Environment:
#   DATABASE_URL  PostgreSQL the app and its tests use
#                 (default postgresql://refapp:refapp@localhost:5432/refapp)
#   APP_DIR       where to generate (default $RUNNER_TEMP or /tmp, sample-<client>)
#   SKIP_E2E=1    stop after the hspec suite
#   CYPRESS_BROWSER  browser passed to cypress run (default chrome)
#   NPM_MIN_RELEASE_AGE_DAYS  only install npm package versions that are at
#                 least this many days old (default 3, 0 turns it off)
#   CYPRESS_DOCKER_IMAGE  run Cypress from this image (for example
#                 cypress/included:16.0.0) instead of the local binary, for
#                 machines that cannot download the Cypress binary
set -euo pipefail

CLIENT="${1:-angular}"
case "$CLIENT" in angular | react | vue) ;; *)
  echo "unknown client framework: $CLIENT" >&2
  exit 2
  ;;
esac

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
APP_DIR="${APP_DIR:-${RUNNER_TEMP:-/tmp}/sample-$CLIENT}"
export DATABASE_URL="${DATABASE_URL:-postgresql://refapp:refapp@localhost:5432/refapp}"
JHIPSTER="$ROOT/node_modules/.bin/jhipster"

# JHipster finds a blueprint by its package name, so the checkout is linked into
# the global node_modules under the name generator-jhipster-servant.
(cd "$ROOT" && npm link --silent > /dev/null)

step() { printf '\n==> %s\n' "$*"; }

if [ -n "${CYPRESS_DOCKER_IMAGE:-}" ]; then
  export CYPRESS_INSTALL_BINARY=0
fi

# The generated application has no lockfile yet, so npm resolves every
# transitive dependency to the newest version that exists right now. A cutoff
# keeps a version published minutes ago out of the run: its tarball may not be
# served yet, and nobody has had time to notice if it is broken or malicious.
# `before` is used because every npm version understands it.
MIN_AGE_DAYS="${NPM_MIN_RELEASE_AGE_DAYS:-3}"
case "$MIN_AGE_DAYS" in '' | *[!0-9]*)
  echo "NPM_MIN_RELEASE_AGE_DAYS must be a whole number of days, got: $MIN_AGE_DAYS" >&2
  exit 2
  ;;
esac
if [ "$MIN_AGE_DAYS" != "0" ]; then
  # Computed with Node, which the script needs anyway: GNU and BSD date disagree on relative dates.
  NPM_CONFIG_BEFORE="$(node -e 'console.log(new Date(Date.now() - Number(process.argv[1]) * 86400000).toISOString())' "$MIN_AGE_DAYS")"
  export NPM_CONFIG_BEFORE
  echo "npm installs only versions published before $NPM_CONFIG_BEFORE"
fi

step "Generating $CLIENT sample in $APP_DIR"
rm -rf "$APP_DIR"
mkdir -p "$APP_DIR"
cd "$APP_DIR"
sed "s/clientFramework angular/clientFramework $CLIENT/" "$ROOT/samples/reference.jdl" > reference.jdl
grep -q "clientFramework $CLIENT" reference.jdl
git init -q
"$JHIPSTER" --blueprints servant import-jdl reference.jdl --no-insight --skip-git --force
git add -A
git -c user.name=sample -c user.email=sample@localhost commit -q -m "generated"

step "Regenerating to check idempotency"
"$JHIPSTER" --blueprints servant import-jdl reference.jdl --no-insight --skip-git --skip-install --force
# Stock JHipster 9.4.0 adds "defaultCommand": "app" to .yo-rc.json on the second
# JDL import of any application, with or without a blueprint. That one line is
# not counted as a change.
CHANGES="$(git diff --unified=0 | grep -E '^[+-]' | grep -vE '^(\+\+\+|---) ' | grep -vF '"defaultCommand": "app"' || true)"
UNTRACKED="$(git ls-files --others --exclude-standard)"
if [ -n "$CHANGES" ] || [ -n "$UNTRACKED" ]; then
  git status --short
  git --no-pager diff | head -200
  echo "regeneration changed files" >&2
  exit 1
fi

step "Formatter and linter"
npm run backend:format:check
npm run backend:lint

step "Building the backend with -Wall -Werror"
npm run backend:build

step "Running the hspec suite"
npm run backend:test

if [ "${SKIP_E2E:-}" = "1" ]; then
  exit 0
fi

step "Building the client"
npm run webapp:build

step "Starting the backend"
npm run backend:start > server.log 2>&1 &
SERVER_PID=$!
trap 'kill $SERVER_PID 2>/dev/null || true' EXIT
for _ in $(seq 1 60); do
  if curl -sf http://localhost:8080/management/health > /dev/null; then break; fi
  if ! kill -0 $SERVER_PID 2> /dev/null; then
    cat server.log
    echo "backend exited" >&2
    exit 1
  fi
  sleep 2
done
curl -sf http://localhost:8080/management/health

step "Running the stock Cypress suite"
if [ -n "${CYPRESS_DOCKER_IMAGE:-}" ]; then
  docker run --rm --network host -v "$APP_DIR:/e2e" -w /e2e --entrypoint cypress "$CYPRESS_DOCKER_IMAGE" \
    run --e2e --browser "${CYPRESS_BROWSER:-chrome}"
else
  npx cypress run --e2e --browser "${CYPRESS_BROWSER:-chrome}"
fi
