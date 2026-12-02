import BaseApplicationGenerator from 'generator-jhipster/generators/base-application';

/**
 * A side-by-side generator for a CI provider this blueprint has no pipeline for. The stock
 * pipeline builds with Maven or Gradle, so generation stops instead of writing one that cannot work.
 * @param {string} provider name shown in the message
 */
export const unsupportedProvider = provider =>
  class extends BaseApplicationGenerator {
    constructor(args, opts, features) {
      super(args, opts, { ...features, sbsBlueprint: true });
    }

    get [BaseApplicationGenerator.INITIALIZING]() {
      return this.asInitializingTaskGroup({
        failOnUnsupportedProvider() {
          throw new Error(`generator-jhipster-servant does not support the CI provider ${provider}. It only supports GitHub Actions.`);
        },
      });
    }
  };
