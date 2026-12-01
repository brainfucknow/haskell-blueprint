import { beforeAll, describe, expect, it } from 'vitest';

import { defaultHelpers as helpers, result } from 'generator-jhipster/testing';

const SUB_GENERATOR = 'server';
const BLUEPRINT_NAMESPACE = `jhipster:${SUB_GENERATOR}`;

const runWith = config =>
  helpers
    .run(BLUEPRINT_NAMESPACE)
    .withJHipsterConfig(config)
    .withOptions({ ignoreNeedlesError: true })
    .withJHipsterGenerators()
    .withConfiguredBlueprint()
    .withBlueprintConfig({});

describe('SubGenerator server of servant JHipster blueprint', () => {
  describe('run', () => {
    beforeAll(async function () {
      await runWith();
    });

    it('should succeed', () => {
      expect(result.getStateSnapshot()).toMatchSnapshot();
    });

    it('writes a Haskell backend and no Spring Boot one', () => {
      result.assertFile(['server/jhipster.cabal', 'server/cabal.project.freeze', 'server/app/Main.hs', 'server/src/App/Api.hs']);
      result.assertNoFile(['pom.xml', 'build.gradle', 'src/main/java', 'mvnw']);
    });

    it('stores the options it decides in the configuration', () => {
      result.assertJsonFileContent('.yo-rc.json', {
        'generator-jhipster': { backendType: 'Servant', cacheProvider: 'no', prodDatabaseType: 'postgresql', authenticationType: 'jwt' },
      });
    });
  });

  describe('options outside the scope', () => {
    it.each([
      ['applicationType', 'microservice'],
      ['applicationType', 'gateway'],
      ['authenticationType', 'oauth2'],
      ['authenticationType', 'session'],
      ['databaseType', 'mongodb'],
      ['prodDatabaseType', 'mysql'],
      ['devDatabaseType', 'h2Disk'],
      ['searchEngine', 'elasticsearch'],
      ['messageBroker', 'kafka'],
      ['websocket', 'spring-websocket'],
      ['cacheProvider', 'ehcache'],
      ['enableHibernateCache', true],
      ['reactive', true],
      ['serviceDiscoveryType', 'consul'],
    ])('stops generation and names %s=%s', async (option, value) => {
      await expect(runWith({ [option]: value })).rejects.toThrow(`does not support option ${option}=${value}`);
    });
  });
});
