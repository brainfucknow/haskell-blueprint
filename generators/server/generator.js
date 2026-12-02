import ServerGenerator from 'generator-jhipster/generators/server';

import { ENTITY_SCOPE_RULES, SCOPE_RULES, scopeViolations } from '../servant-constants.js';

const IN_SCOPE_DEFAULTS = {
  applicationType: 'monolith',
  authenticationType: 'jwt',
  databaseType: 'sql',
  prodDatabaseType: 'postgresql',
  devDatabaseType: 'postgresql',
  cacheProvider: 'no',
  enableHibernateCache: false,
  reactive: false,
  backendType: 'Servant',
};

export default class extends ServerGenerator {
  constructor(args, opts, features) {
    super(args, opts, { ...features, checkBlueprint: true });
  }

  async beforeQueue() {
    await this.dependsOnBootstrap('server');
    await this.dependsOnJHipster('common');
  }

  get [ServerGenerator.CONFIGURING]() {
    return this.asConfiguringTaskGroup({
      failOnOutOfScopeOptions() {
        const violations = scopeViolations(this.jhipsterConfig, SCOPE_RULES);
        if (violations.length > 0) {
          throw new Error(violations.join('\n'));
        }
      },
      applyInScopeDefaults() {
        for (const [option, value] of Object.entries(IN_SCOPE_DEFAULTS)) {
          this.jhipsterConfig[option] ??= value;
        }
      },
    });
  }

  get [ServerGenerator.COMPOSING]() {
    return this.asComposingTaskGroup({
      async composeServantServer() {
        await this.composeWithJHipster('jhipster-servant:servant-server');
      },
    });
  }

  get [ServerGenerator.CONFIGURING_EACH_ENTITY]() {
    return this.asConfiguringEachEntityTaskGroup({
      ...super.configuringEachEntity,
      failOnOutOfScopeEntityOptions({ entityName, entityConfig }) {
        const violations = scopeViolations(entityConfig, ENTITY_SCOPE_RULES, `entity ${entityName} with `);
        if (violations.length > 0) {
          throw new Error(violations.join('\n'));
        }
      },
    });
  }
}
