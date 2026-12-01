import { SERVER_DIR } from '../servant-constants.js';

const LIBRARY_MODULES = [
  'Account',
  'Auth',
  'Config',
  'Enum',
  'Env',
  'Error',
  'Mail',
  'Management',
  'Migration',
  'Orphans',
  'Pagination',
  'Rest',
  'Server',
  'Static',
  'Types',
  'User/Repository',
  'User/Types',
  'UserManagement',
  'Validation',
];

const serverBlock = block => ({ path: SERVER_DIR, ...block });

/** Files written once per application. */
export const serverFiles = {
  docker: [
    {
      templates: ['Dockerfile', { sourceFile: 'dockerignore', destinationFile: '.dockerignore' }],
    },
  ],
  project: [
    serverBlock({
      templates: ['cabal.project', 'README.md', { sourceFile: 'env', destinationFile: '.env.example' }, 'src/App/Info.hs'],
    }),
    serverBlock({
      transform: false,
      templates: [
        'cabal.project.freeze',
        'fourmolu.yaml',
        '.hlint.yaml',
        { sourceFile: 'gitignore', destinationFile: '.gitignore' },
        'app/Main.hs',
        'models/User.persistentmodels',
        'migrations/00000000000000_initial_schema.sql',
        'migrations/dev/00000000000001_default_accounts.sql',
        'migrations/dev/index.txt',
      ],
    }),
  ],
  // Hand-written modules, the same for every application.
  library: [
    serverBlock({
      transform: false,
      templates: LIBRARY_MODULES.map(module => `src/JHipster/${module}.hs`),
    }),
  ],
  tests: [
    serverBlock({
      transform: false,
      templates: [
        'test/TestSupport.hs',
        ...['Account', 'Management', 'Migration', 'Pagination', 'Types', 'UserManagement', 'Validation'].map(
          name => `test/JHipster/${name}Spec.hs`,
        ),
      ],
    }),
  ],
  // Entities register themselves in these files through needles, so they are only written when missing.
  needleFiles: [
    serverBlock({
      templates: [{ sourceFile: '_baseName_.cabal', destinationFile: data => `${data.dasherizedBaseName}.cabal`, override: false }],
    }),
    serverBlock({
      transform: false,
      templates: ['src/App/Api.hs', 'src/App/Model.hs', 'migrations/index.txt', 'test/Spec.hs'].map(file => ({
        sourceFile: file,
        destinationFile: file,
        override: false,
      })),
    }),
  ],
};
