import { beforeAll, describe, expect, it } from 'vitest';

import { defaultHelpers as helpers, result } from 'generator-jhipster/testing';

const run = provider =>
  helpers
    .run(`jhipster:ci-cd:${provider}`)
    .withJHipsterConfig({ testFrameworks: ['cypress'] })
    .withOptions({ ignoreNeedlesError: true })
    .withJHipsterGenerators()
    .withConfiguredBlueprint()
    .withBlueprintConfig({});

describe('SubGenerator ci-cd of servant JHipster blueprint', () => {
  describe('GitHub Actions', () => {
    beforeAll(async function () {
      await run('github');
    });

    it('writes a workflow that builds with GHC and Cabal', () => {
      expect(result.getSnapshot('**/.github/workflows/main.yml')).toMatchSnapshot();
    });

    it('does not set up a JDK', () => {
      result.assertNoFileContent('.github/workflows/main.yml', /setup-java|mvnw|gradlew/);
    });
  });

  describe('providers without a pipeline', () => {
    it.each(['jenkins', 'gitlab', 'azure', 'travis', 'circle'])('stops generation for %s', async provider => {
      await expect(run(provider)).rejects.toThrow(/does not support the CI provider .*It only supports GitHub Actions/);
    });
  });
});
