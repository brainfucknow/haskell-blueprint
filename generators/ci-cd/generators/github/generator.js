import BaseApplicationGenerator from 'generator-jhipster/generators/base-application';

import { CABAL_VERSION, FOURMOLU_VERSION, GHC_VERSION, HLINT_VERSION, SERVER_DIR } from '../../../servant-constants.js';

/**
 * Side by side with the stock GitHub Actions generator. The workflow template in this folder
 * replaces the stock one: it sets up GHC and Cabal instead of a JDK.
 */
export default class extends BaseApplicationGenerator {
  constructor(args, opts, features) {
    super(args, opts, { ...features, sbsBlueprint: true });
  }

  get [BaseApplicationGenerator.PREPARING]() {
    return this.asPreparingTaskGroup({
      toolchain({ application }) {
        Object.assign(application, {
          ghcVersion: GHC_VERSION,
          cabalVersion: CABAL_VERSION,
          hlintVersion: HLINT_VERSION,
          fourmoluVersion: FOURMOLU_VERSION,
          servantServerDir: SERVER_DIR,
        });
      },
    });
  }
}
