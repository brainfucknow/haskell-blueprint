import { beforeAll, describe, expect, it } from 'vitest';

import { defaultHelpers as helpers, result } from 'generator-jhipster/testing';

describe('SubGenerator docker of servant JHipster blueprint', () => {
  describe('run', () => {
    beforeAll(async function () {
      await helpers
        .run('jhipster:docker')
        .withJHipsterConfig({ jwtSecretKey: 'c2VjcmV0' })
        .withOptions({ ignoreNeedlesError: true })
        .withJHipsterGenerators()
        .withConfiguredBlueprint()
        .withBlueprintConfig({});
    });

    it('should succeed', () => {
      expect(result.getStateSnapshot()).toMatchSnapshot();
    });

    it('writes a compose file for the application and its PostgreSQL', () => {
      expect(result.getSnapshot('**/docker/{app,services}.yml')).toMatchSnapshot();
    });
  });
});
