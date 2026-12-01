import { randomBytes } from 'node:crypto';

import BaseApplicationGenerator from 'generator-jhipster/generators/base-application';

import { CABAL_VERSION, FOURMOLU_VERSION, GHC_VERSION, HLINT_VERSION, SERVER_DIR } from '../servant-constants.js';

import { entityFiles, enumFiles } from './entity-files.js';
import { serverFiles } from './files.js';
import { importNames, prepareEntity } from './support/haskell.js';
import { emptyState, planMigrations } from './support/migrations.js';
import { addAboveNeedle, addImportAboveNeedle } from './support/needles.js';
import { sampleValue } from './support/samples.js';

const MIGRATIONS_DIR = `${SERVER_DIR}migrations/`;
const STATE_FILE = `${MIGRATIONS_DIR}schema-state.json`;

export default class extends BaseApplicationGenerator {
  async beforeQueue() {
    await this.dependsOnJHipster('server');
  }

  get [BaseApplicationGenerator.CONFIGURING]() {
    return this.asConfiguringTaskGroup({
      // Stored so that regenerating keeps the development secret stable.
      jwtSecret() {
        this.jhipsterConfig.jwtSecretKey ??= randomBytes(64).toString('base64');
      },
    });
  }

  get [BaseApplicationGenerator.COMPOSING]() {
    return this.asComposingTaskGroup({
      async composeDocker() {
        await this.composeWithJHipster('docker');
      },
    });
  }

  get [BaseApplicationGenerator.PREPARING]() {
    return this.asPreparingTaskGroup({
      toolchain({ application }) {
        Object.assign(application, {
          ghcVersion: GHC_VERSION,
          cabalVersion: CABAL_VERSION,
          hlintVersion: HLINT_VERSION,
          fourmoluVersion: FOURMOLU_VERSION,
          jwtSecretKey: this.jhipsterConfig.jwtSecretKey,
        });
      },
    });
  }

  get [BaseApplicationGenerator.WRITING]() {
    return this.asWritingTaskGroup({
      async writeServer({ application }) {
        await this.writeFiles({ sections: serverFiles, context: application });
      },
      // server/.env is ignored by git. It is the example plus the development signing key, so a
      // generated application starts as it is. The key never goes into a tracked file.
      writeLocalEnv({ application }) {
        const example = this.readDestination(`${SERVER_DIR}.env.example`);
        this.writeDestination(
          `${SERVER_DIR}.env`,
          example.replace(/^JWT_BASE64_SECRET=$/m, `JWT_BASE64_SECRET=${application.jwtSecretKey}`),
        );
      },
    });
  }

  get [BaseApplicationGenerator.POST_PREPARING_EACH_ENTITY]() {
    return this.asPostPreparingEachEntityTaskGroup({
      // Runs after JHipster resolved fields and relationships. Fails on anything the templates cannot express.
      haskellView({ entity }) {
        if (entity.builtIn || entity.skipServer) return;
        entity.hs = prepareEntity(entity);
      },
    });
  }

  get [BaseApplicationGenerator.WRITING_ENTITIES]() {
    return this.asWritingEntitiesTaskGroup({
      async writeEntities({ application, entities }) {
        for (const entity of entities.filter(candidate => candidate.hs)) {
          await this.writeFiles({ sections: entityFiles, context: { ...application, hs: entity.hs, sample: sampleValue, importNames } });
          for (const { type, values } of entity.hs.enums) {
            await this.writeFiles({ sections: enumFiles, context: { ...application, enumType: type, enumValues: values } });
          }
        }
      },
    });
  }

  get [BaseApplicationGenerator.POST_WRITING_ENTITIES]() {
    return this.asPostWritingEntitiesTaskGroup({
      registerEntities({ application, entities }) {
        const cabalFile = `${SERVER_DIR}${application.dasherizedBaseName}.cabal`;
        for (const { hs } of entities.filter(candidate => candidate.hs)) {
          const modules = [
            ...hs.enums.map(({ type }) => `App.Enum.${type}`),
            `App.Domain.${hs.type}`,
            `App.Repository.${hs.type}`,
            `App.Web.Rest.${hs.type}`,
            ...(hs.withService ? [`App.Service.${hs.type}`] : []),
            ...(hs.withDto ? [`App.Service.Dto.${hs.dto}`, `App.Service.Mapper.${hs.type}Mapper`] : []),
          ];
          this.editFile(
            cabalFile,
            ...modules.map(module => addAboveNeedle('cabal-add-module', `    ${module}`)),
            addAboveNeedle('cabal-add-test-module', `    App.Web.Rest.${hs.type}Spec`),
          );
          this.editFile(
            `${SERVER_DIR}src/App/Model.hs`,
            ...hs.enums.map(({ type }) => addImportAboveNeedle('model-add-import', `import App.Enum.${type} (${type})`)),
            addAboveNeedle('model-add-file', `       , "models/${hs.type}.persistentmodels"`),
          );
          this.editFile(
            `${SERVER_DIR}src/App/Api.hs`,
            addImportAboveNeedle('api-add-import', `import App.Web.Rest.${hs.type} (${hs.type}Api, ${hs.functions.server})`),
            addAboveNeedle('api-add-type', `    :<|> ${hs.type}Api`),
            addAboveNeedle('api-add-server', `    :<|> ${hs.functions.server}`),
          );
          this.editFile(
            `${SERVER_DIR}test/Spec.hs`,
            addImportAboveNeedle('spec-add-import', `import App.Web.Rest.${hs.type}Spec qualified`),
            addAboveNeedle('spec-add-spec', `  App.Web.Rest.${hs.type}Spec.spec ctx`),
          );
        }
      },
      // New SQL files for whatever changed since the last run. Existing files are never rewritten.
      writeMigrations({ entities }) {
        const state = this.readDestinationJSON(STATE_FILE) ?? emptyState();
        const before = JSON.stringify(state);
        const files = planMigrations(
          state,
          entities.filter(candidate => candidate.hs).map(entity => entity.hs),
          this.options.reproducible ? new Date(0) : new Date(),
        );
        for (const { name, content } of files) {
          this.writeDestination(`${MIGRATIONS_DIR}${name}`, content);
          this.editFile(`${MIGRATIONS_DIR}index.txt`, addAboveNeedle('migration-add-file', name));
        }
        if (JSON.stringify(state) !== before) {
          this.writeDestinationJSON(STATE_FILE, state);
        }
      },
    });
  }

  get [BaseApplicationGenerator.POST_WRITING]() {
    return this.asPostWritingTaskGroup({
      npmScripts({ application }) {
        const server = SERVER_DIR.replace(/\/$/, '');
        this.packageJson.merge({
          scripts: {
            'app:start': 'npm run backend:start',
            'backend:build': `cd ${server} && cabal build all`,
            'backend:format': `cd ${server} && fourmolu --mode inplace app src test`,
            'backend:format:check': `cd ${server} && fourmolu --mode check app src test`,
            'backend:lint': `cd ${server} && hlint app src test`,
            'backend:start': `cd ${server} && cabal run ${application.dasherizedBaseName}`,
            'backend:test': `cd ${server} && cabal test --test-show-details=direct`,
            'ci:backend:test': 'npm run backend:format:check && npm run backend:lint && npm run backend:build && npm run backend:test',
            'ci:e2e:package': 'npm run backend:build && npm run webapp:build',
            'ci:e2e:run': 'concurrently -k -s first -n application,e2e -c red,blue npm:ci:e2e:server:start npm:e2e:headless',
            'ci:e2e:server:start': 'npm run backend:start',
            'ci:server:await': `echo "Waiting for server at port ${application.serverPort} to start" && wait-on -t 600000 http-get://127.0.0.1:${application.serverPort}/management/health && echo "Server at port ${application.serverPort} started"`,
          },
        });
      },
    });
  }
}
