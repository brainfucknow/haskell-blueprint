import { basename } from 'node:path';
import { fileURLToPath } from 'node:url';

import { defineDefaults } from 'generator-jhipster/testing';

const packagePath = fileURLToPath(new URL('./', import.meta.url));

// Yeoman derives the namespace of a generator from the folder of its package.
if (basename(packagePath) !== 'generator-jhipster-servant') {
  console.warn(
    `The checkout is in a folder named ${basename(packagePath)}. The generator tests only find the blueprint when the folder is named generator-jhipster-servant, or after "npm link".`,
  );
}

await defineDefaults({
  blueprint: 'generator-jhipster-servant',
  blueprintPackagePath: packagePath,
});
