import BaseApplicationGenerator from 'generator-jhipster/generators/base-application';

import { SERVER_DIR } from '../../../servant-constants.js';

export default class extends BaseApplicationGenerator {
  constructor(args, opts, features) {
    super(args, opts, { ...features, sbsBlueprint: true });
  }

  get [BaseApplicationGenerator.LOADING]() {
    return this.asLoadingTaskGroup({
      servantDefaults({ applicationDefaults }) {
        applicationDefaults({
          __override__: true,
          backendType: 'Servant',
          backendTypeJavaAny: false,
          backendTypeSpringBoot: false,
          // Metrics, logs, configuration and API docs pages need Spring actuator endpoints.
          withAdminUi: false,
          servantServerDir: SERVER_DIR,
          clientDistDir: `${SERVER_DIR}static/`,
          temporaryDir: 'tmp/',
          dockerServicesDir: 'docker/',
        });
      },
    });
  }

  get [BaseApplicationGenerator.PREPARING]() {
    return this.asPreparingTaskGroup({
      keepAdminUiOff({ application }) {
        application.withAdminUi = false;
      },
    });
  }

  get [BaseApplicationGenerator.PREPARING_EACH_ENTITY]() {
    return this.asPreparingEachEntityTaskGroup({
      // JHipster only writes the Angular authority screens for a Spring Boot backend, but the
      // Angular user management imports them. This backend serves /api/authorities as well.
      authorityClient({ application, entity }) {
        if (entity.builtInAuthority) {
          entity.skipClient = !application.clientFrameworkAngular;
        }
      },
    });
  }
}
