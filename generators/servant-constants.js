export const SERVER_DIR = 'server/';

export const GHC_VERSION = '9.10.3';
export const CABAL_VERSION = '3.14';
export const HLINT_VERSION = '3.10';
export const FOURMOLU_VERSION = '0.19.0.1';

/**
 * Options this blueprint does not implement. Each entry names the option, the
 * values that are accepted and what the blueprint supports instead.
 */
export const SCOPE_RULES = [
  { option: 'applicationType', allowed: ['monolith'], supported: 'monolith applications' },
  { option: 'authenticationType', allowed: ['jwt'], supported: 'JWT authentication' },
  { option: 'databaseType', allowed: ['sql'], supported: 'PostgreSQL' },
  { option: 'prodDatabaseType', allowed: ['postgresql'], supported: 'PostgreSQL' },
  { option: 'devDatabaseType', allowed: ['postgresql'], supported: 'PostgreSQL' },
  { option: 'reactive', allowed: [false], supported: 'the non reactive stack' },
  { option: 'serviceDiscoveryType', allowed: [false, 'no'], supported: 'applications without service discovery' },
  { option: 'searchEngine', allowed: [false, 'no'], supported: 'applications without a search engine' },
  { option: 'messageBroker', allowed: [false, 'no'], supported: 'applications without a message broker' },
  { option: 'websocket', allowed: [false, 'no'], supported: 'applications without websockets' },
  { option: 'cacheProvider', allowed: ['no'], supported: 'applications without a cache' },
  { option: 'enableHibernateCache', allowed: [false], supported: 'applications without a cache' },
];

export const ENTITY_SCOPE_RULES = [
  { option: 'jpaMetamodelFiltering', allowed: [false], supported: 'entities without filtering' },
  { option: 'searchEngine', allowed: [false, 'no'], supported: 'entities without a search engine' },
  { option: 'readOnly', allowed: [false], supported: 'writable entities' },
  { option: 'embedded', allowed: [false], supported: 'entities with their own table' },
];

const describe = value => (value === undefined ? 'undefined' : JSON.stringify(value));

/**
 * @param {Record<string, unknown>} config
 * @param {typeof SCOPE_RULES} rules
 * @param {string} [subject]
 * @returns {string[]} one message per option that is out of scope
 */
export const scopeViolations = (config, rules, subject = '') =>
  rules
    .filter(({ option, allowed }) => config[option] !== undefined && !allowed.includes(config[option]))
    .map(
      ({ option, supported }) =>
        `generator-jhipster-servant does not support ${subject}option ${option}=${describe(config[option]).replaceAll('"', '')}. It only supports ${supported}.`,
    );
