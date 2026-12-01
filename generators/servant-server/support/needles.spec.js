import { describe, expect, it } from 'vitest';

import { addAboveNeedle, addImportAboveNeedle } from './needles.js';

const source = `import JHipster.Env (AppM)
import Servant

-- jhipster-needle-api-add-import - JHipster will add entity imports here

type EntityApi =
  EmptyAPI

-- jhipster-needle-api-add-type - JHipster will add entity API types here
`;

describe('addAboveNeedle', () => {
  it('adds the line after the code above the needle, before the blank line', () => {
    expect(addAboveNeedle('api-add-type', '    :<|> DepartmentApi')(source, 'Api.hs')).toContain(
      '  EmptyAPI\n    :<|> DepartmentApi\n\n-- jhipster-needle-api-add-type',
    );
  });

  it('does not add a line twice', () => {
    const edit = addAboveNeedle('api-add-type', '    :<|> DepartmentApi');
    const once = edit(source, 'Api.hs');
    expect(edit(once, 'Api.hs')).toBe(once);
  });

  it('names the file and the needle when the needle is gone', () => {
    expect(() => addAboveNeedle('missing', 'x')(source, 'Api.hs')).toThrow(/jhipster-needle-missing not found in Api.hs/);
  });
});

describe('addImportAboveNeedle', () => {
  it('keeps the import block sorted by module name', () => {
    const edited = addImportAboveNeedle('api-add-import', 'import App.Web.Rest.Department (DepartmentApi, departmentServer)')(
      source,
      'Api.hs',
    );
    expect(
      edited.startsWith(
        'import App.Web.Rest.Department (DepartmentApi, departmentServer)\nimport JHipster.Env (AppM)\nimport Servant\n\n-- jhipster-needle',
      ),
    ).toBe(true);
  });

  it('sorts qualified imports by module name too', () => {
    const edited = addImportAboveNeedle('api-add-import', 'import Network.Wai qualified as Wai')(source, 'Api.hs');
    expect(edited.split('\n').slice(0, 3)).toEqual(['import JHipster.Env (AppM)', 'import Network.Wai qualified as Wai', 'import Servant']);
  });
});
