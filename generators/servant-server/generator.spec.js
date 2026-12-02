import { beforeAll, describe, expect, it } from 'vitest';
import { join } from 'node:path';

import { defaultHelpers as helpers, result } from 'generator-jhipster/testing';

const application = `
application {
  config {
    baseName library
    clientFramework no
    skipClient true
  }
  entities *
}
`;

const firstModel = `
enum Genre { NOVEL, POETRY }

entity Author {
  name String required maxlength(80)
  born LocalDate
}

entity Book {
  title String required unique
  genre Genre
  price BigDecimal min(0)
  cover ImageBlob
}

relationship ManyToOne {
  Book{author(name) required} to Author
}

paginate Book with pagination
`;

const laterModel = `
${firstModel}

entity Shelf {
  code String required
}

relationship ManyToMany {
  Shelf{book(title)} to Book{shelf}
}

dto Shelf with mapstruct
service Shelf with serviceClass
`;

const serverFiles = '**/server/{models,migrations,src/App,test/App}/**';

const runJdl = jdl =>
  helpers.runJDL(`${application}${jdl}`).withOptions({ reproducible: true }).withJHipsterGenerators().withConfiguredBlueprint();

const runJdlAgain = jdl =>
  helpers
    .runJDLInApplication(`${application}${jdl}`)
    .withOptions({ reproducible: true })
    .withJHipsterGenerators()
    .withConfiguredBlueprint();

// Read through the file system of the run: the snapshot of a run only holds the files that run wrote.
const stored = file => result.fs.read(join(result.cwd, file));

// The index lists every migration, so it also tells which files exist.
const migrationFiles = () =>
  stored('server/migrations/index.txt')
    .split('\n')
    .filter(line => line.endsWith('.sql'));

const migrationContents = () => Object.fromEntries(migrationFiles().map(file => [file, stored(`server/migrations/${file}`)]));

describe('SubGenerator servant-server of servant JHipster blueprint', () => {
  describe('entities from a JDL', () => {
    beforeAll(async function () {
      await runJdl(firstModel);
    });

    it('writes models, migrations and one module set per entity', () => {
      expect(result.getSnapshot(serverFiles)).toMatchSnapshot();
    });

    it('registers every entity through the needles', () => {
      result.assertFileContent('server/library.cabal', /App\.Domain\.Author\n {4}App\.Repository\.Author\n {4}App\.Web\.Rest\.Author/);
      result.assertFileContent('server/library.cabal', 'App.Web.Rest.BookSpec');
      result.assertFileContent('server/src/App/Api.hs', '    :<|> AuthorApi\n    :<|> BookApi\n');
      result.assertFileContent('server/src/App/Api.hs', '    :<|> authorServer\n    :<|> bookServer\n');
      result.assertFileContent('server/src/App/Model.hs', 'import App.Enum.Genre (Genre)');
      result.assertFileContent('server/src/App/Model.hs', ', "models/Book.persistentmodels"');
      result.assertFileContent('server/test/Spec.hs', '  App.Web.Rest.BookSpec.spec ctx');
    });

    it('lists the migrations in apply order: tables, then constraints', () => {
      expect(result.getSnapshot('**/server/migrations/index.txt')).toMatchSnapshot();
    });

    it('does not write a service or DTO unless the entity asks for one', () => {
      result.assertNoFile(['server/src/App/Service/Book.hs', 'server/src/App/Service/Dto/BookDTO.hs']);
    });

    describe('generating the same model again', () => {
      let before;
      let migrationsBefore;

      beforeAll(async function () {
        before = result.getSnapshot('**/server/**');
        migrationsBefore = migrationFiles();
        await runJdlAgain(firstModel);
      });

      it('changes nothing', () => {
        const after = Object.fromEntries(Object.keys(before).map(file => [file, stored(file)]));
        expect(after).toEqual(Object.fromEntries(Object.entries(before).map(([file, { contents }]) => [file, contents])));
      });

      it('writes no new migration', () => {
        expect(migrationFiles()).toEqual(migrationsBefore);
      });
    });

    describe('adding an entity later', () => {
      let earlierMigrations;
      let earlierFiles;

      beforeAll(async function () {
        earlierFiles = migrationFiles();
        earlierMigrations = migrationContents();
        await runJdlAgain(laterModel);
      });

      it('adds migrations for the new entity only', () => {
        const added = migrationFiles().filter(file => !earlierFiles.includes(file));
        expect(added).toHaveLength(2);
        expect(added.every(file => file.endsWith('_Shelf.sql'))).toBe(true);
      });

      it('leaves every earlier migration byte for byte the same', () => {
        expect(migrationContents()).toMatchObject(earlierMigrations);
      });

      it('appends the new files to the end of the index', () => {
        result.assertFileContent(
          'server/migrations/index.txt',
          /_added_entity_constraints_Book\.sql\n\d+_added_entity_Shelf\.sql\n\d+_added_entity_constraints_Shelf\.sql\n# jhipster-needle/,
        );
      });

      it('registers the new entity next to the existing ones', () => {
        result.assertFileContent('server/src/App/Api.hs', '    :<|> BookApi\n    :<|> ShelfApi\n');
        result.assertFileContent('server/library.cabal', 'App.Service.Mapper.ShelfMapper');
      });

      it('writes the service, DTO and mapper the entity asks for', () => {
        expect(result.getSnapshot('**/server/src/App/{Service,Web/Rest}/**/Shelf*.hs')).toMatchSnapshot();
      });
    });
  });

  describe('entity options outside the scope', () => {
    it.each([
      ['filter Author', /does not support entity Author with option jpaMetamodelFiltering=true/],
      ['readOnly Author', /does not support entity Author with option readOnly=true/],
    ])('stops generation for "%s"', async (option, message) => {
      await expect(runJdl(`${firstModel}\nservice Author with serviceClass\n${option}\n`)).rejects.toThrow(message);
    });

    it('stops generation for an id that is not a generated Long', async () => {
      await expect(runJdl('entity Tag { @Id code String required }')).rejects.toThrow(/does not support the primary key of entity Tag/);
    });
  });
});
