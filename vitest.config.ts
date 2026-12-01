import { defaultExclude, defineConfig } from 'vitest/config';

export default defineConfig({
  test: {
    pool: 'forks',
    hookTimeout: 20000,
    exclude: [...defaultExclude.filter(val => val !== '**/cypress/**'), '**/templates/**', '**/resources/**'],
    setupFiles: ['./vitest.test-setup.ts'],
    // On Node 24 every generator run of the JHipster test helpers ends with two aborted file
    // streams, after the generation itself has completed. Only that abort is ignored.
    onUnhandledError(error) {
      if (error.name === 'AbortError' && (error as { code?: string }).code === 'ABORT_ERR') {
        return false;
      }
    },
  },
});
