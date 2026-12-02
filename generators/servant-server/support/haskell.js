/**
 * Derives the Haskell view of JHipster entities: names, types, validation
 * rules. Templates only print what is computed here.
 */

const RESERVED = new Set([
  'case',
  'class',
  'data',
  'default',
  'deriving',
  'do',
  'else',
  'forall',
  'foreign',
  'if',
  'import',
  'in',
  'infix',
  'infixl',
  'infixr',
  'instance',
  'let',
  'module',
  'newtype',
  'of',
  'then',
  'type',
  'where',
  'pattern',
  'proc',
  'rec',
  'mdo',
  'family',
  'role',
  'qualified',
  'hiding',
  'as',
]);

export const upperFirst = text => text.charAt(0).toUpperCase() + text.slice(1);
export const lowerFirst = text => text.charAt(0).toLowerCase() + text.slice(1);

/** A record field or variable name that is valid Haskell. */
export const hsName = name => {
  const candidate = lowerFirst(name.replaceAll(/[^A-Za-z0-9_']/g, '_'));
  return RESERVED.has(candidate) ? `${candidate}_` : candidate;
};

/**
 * The names of an import list in the order Fourmolu keeps them: code point order, operators last.
 * @param {string[]} items
 */
export const importNames = items => {
  const unique = [...new Set(items)];
  const operators = unique.filter(item => item.startsWith('(')).sort();
  const names = unique.filter(item => !item.startsWith('(')).sort();
  return [...names, ...operators].join(', ');
};

export const hsString = text => `"${String(text).replaceAll('\\', '\\\\').replaceAll('"', '\\"')}"`;

/**
 * The mapping of JDL field types. `hs` is the Haskell type, `sql` the column type,
 * `wrapper` the newtype that carries the JSON encoding when the Haskell type has none.
 */
export const FIELD_TYPES = {
  String: { hs: 'Text', sql: 'varchar(255)', json: 'string' },
  Integer: { hs: 'Int32', sql: 'integer', json: 'number' },
  Long: { hs: 'Int64', sql: 'bigint', json: 'number' },
  BigDecimal: { hs: 'Scientific', sql: 'numeric(21,2)', json: 'number', wrapper: { type: 'Decimal', unwrap: 'fromDecimal' } },
  Float: { hs: 'Float', sql: 'real', json: 'number' },
  Double: { hs: 'Double', sql: 'double precision', json: 'number' },
  Boolean: { hs: 'Bool', sql: 'boolean', json: 'boolean' },
  LocalDate: { hs: 'Day', sql: 'date', json: 'string, yyyy-mm-dd' },
  ZonedDateTime: { hs: 'UTCTime', sql: 'timestamptz', json: 'string, ISO-8601 instant' },
  Instant: { hs: 'UTCTime', sql: 'timestamptz', json: 'string, ISO-8601 instant' },
  Duration: { hs: 'Duration', sql: 'bigint', json: 'string, ISO-8601 duration' },
  LocalTime: { hs: 'TimeOfDay', sql: 'time', json: 'string, hh:mm:ss' },
  UUID: { hs: 'UUID', sql: 'uuid', json: 'string' },
  Blob: { hs: 'ByteString', sql: 'bytea', json: 'string, base64', wrapper: { type: 'Base64', unwrap: 'fromBase64' } },
  TextBlob: { hs: 'Text', sql: 'text', json: 'string' },
  Enum: { hs: 'the enum type', sql: 'varchar(255)', json: 'string, the constant name' },
};

const fieldKind = field => {
  if (field.fieldIsEnum) return 'Enum';
  if (field.fieldType === 'byte[]') return field.blobContentTypeText || field.fieldTypeBlobContent === 'text' ? 'TextBlob' : 'Blob';
  return field.fieldType;
};

const validationRules = (field, kind) => {
  const rules = [];
  const has = rule => field.fieldValidateRules?.includes(rule);
  if (has('minlength') || has('maxlength')) {
    rules.push(`size ${field.fieldValidateRulesMinlength ?? 0} ${field.fieldValidateRulesMaxlength ?? 2147483647}`);
  }
  if (has('pattern')) rules.push(`matches ${hsString(field.fieldValidateRulesPattern)}`);
  if (has('min')) rules.push(`atLeast ${numberLiteral(field.fieldValidateRulesMin)} ${hsString(field.fieldValidateRulesMin)}`);
  if (has('max')) rules.push(`atMost ${numberLiteral(field.fieldValidateRulesMax)} ${hsString(field.fieldValidateRulesMax)}`);
  if (kind === 'Blob' && (has('minbytes') || has('maxbytes'))) {
    rules.push(`byteSize ${field.fieldValidateRulesMinbytes ?? 0} ${field.fieldValidateRulesMaxbytes ?? 2147483647}`);
  }
  return rules;
};

const numberLiteral = value => (Number(value) < 0 ? `(${value})` : `${value}`);

const prepareField = (entity, field) => {
  const kind = fieldKind(field);
  const mapping = FIELD_TYPES[kind];
  if (!mapping) {
    throw new Error(`generator-jhipster-servant does not support field type ${field.fieldType} of ${entity.name}.${field.fieldName}.`);
  }
  const hsType = kind === 'Enum' ? field.fieldType : mapping.hs;
  const required = Boolean(field.fieldValidationRequired);
  const sqlType = kind === 'String' && field.fieldValidateRulesMaxlength ? `varchar(${field.fieldValidateRulesMaxlength})` : mapping.sql;
  const base = {
    jsonName: field.fieldName,
    name: hsName(field.fieldName),
    kind,
    hsType,
    enumType: kind === 'Enum' ? field.fieldType : undefined,
    wrapper: mapping.wrapper,
    required,
    unique: Boolean(field.fieldValidationUnique),
    rules: validationRules(field, kind),
    column: field.columnName,
    sqlType,
    rowField: `${lowerFirst(entity.entityClass)}${upperFirst(field.fieldName)}`,
    entityField: `${entity.entityClass}${upperFirst(field.fieldName)}`,
    sortable: kind !== 'Blob',
    source: field,
  };
  if (kind !== 'Blob') return [base];
  const contentTypeName = field.contentTypeFieldName ?? `${field.fieldName}ContentType`;
  return [
    base,
    {
      jsonName: contentTypeName,
      name: hsName(contentTypeName),
      kind: 'String',
      hsType: 'Text',
      required: false,
      unique: false,
      rules: [],
      column: `${field.columnName}_content_type`,
      sqlType: 'varchar(255)',
      rowField: `${lowerFirst(entity.entityClass)}${upperFirst(contentTypeName)}`,
      entityField: `${entity.entityClass}${upperFirst(contentTypeName)}`,
      sortable: true,
      contentTypeOf: base,
    },
  ];
};

const otherEntityInfo = relationship => {
  const other = relationship.otherEntity;
  if (other.builtInUser || relationship.otherEntityUser) {
    return { type: 'User', table: 'jhi_user', refFunction: 'userRef', refModule: 'JHipster.User.Types', isUser: true };
  }
  if (other.builtIn) {
    throw new Error(`generator-jhipster-servant does not support relationships to the built-in entity ${other.name}.`);
  }
  return {
    type: other.entityClass,
    table: other.entityTableName,
    refFunction: `${lowerFirst(other.entityClass)}Ref`,
    refModule: `App.Domain.${other.entityClass}`,
    isUser: false,
  };
};

const prepareRelationship = (entity, relationship) => {
  if (relationship.options?.id || relationship.id) {
    throw new Error(
      `generator-jhipster-servant does not support the id option on relationship ${entity.name}.${relationship.relationshipName}. It only supports generated Long ids.`,
    );
  }
  const owned = relationship.relationshipManyToOne || (relationship.relationshipOneToOne && relationship.ownerSide);
  const ownedMany = relationship.relationshipManyToMany && relationship.ownerSide;
  const jsonName = relationship.propertyName;
  if (!owned && !ownedMany) {
    return { kind: 'inverse', jsonName, name: hsName(jsonName) };
  }
  const other = otherEntityInfo(relationship);
  const displayField = relationship.otherEntityField && relationship.otherEntityField !== 'id' ? relationship.otherEntityField : undefined;
  const common = {
    jsonName,
    name: hsName(jsonName),
    variable: `${hsName(relationship.relationshipName)}Rel`,
    other,
    displayField,
    displayEntityField: displayField ? `${other.type}${upperFirst(displayField)}` : undefined,
  };
  if (owned) {
    const fkName = `${relationship.relationshipName}Id`;
    return {
      ...common,
      kind: 'toOne',
      required: Boolean(relationship.relationshipRequired),
      unique: Boolean(relationship.relationshipOneToOne),
      column: `${relationship.columnName}_id`,
      rowField: `${lowerFirst(entity.entityClass)}${upperFirst(fkName)}`,
      entityField: `${entity.entityClass}${upperFirst(fkName)}`,
      modelField: fkName,
    };
  }
  const linkType = `Rel${entity.entityClass}${upperFirst(relationship.relationshipName)}`;
  const ownerColumn = `${entity.entityTableName}_id`;
  const otherColumn = `${relationship.columnName}_id`;
  return {
    ...common,
    kind: 'toMany',
    linkType,
    linkTable: relationship.joinTable?.name ?? `rel_${entity.entityTableName}__${relationship.columnName}`,
    ownerColumn,
    otherColumn: otherColumn === ownerColumn ? `other_${otherColumn}` : otherColumn,
    setter: `set${upperFirst(jsonName)}`,
  };
};

/**
 * @param {object} entity a prepared JHipster entity
 * @returns {object} what the Haskell templates print
 */
export const prepareEntity = entity => {
  const { primaryKey } = entity;
  if (!primaryKey || primaryKey.composite || primaryKey.type !== 'Long' || primaryKey.name !== 'id') {
    throw new Error(
      `generator-jhipster-servant does not support the primary key of entity ${entity.name}. It only supports a generated Long id named id.`,
    );
  }
  const type = entity.entityClass;
  const fields = entity.fields.filter(field => !field.id).flatMap(field => prepareField(entity, field));
  const relationships = entity.relationships.map(relationship => prepareRelationship(entity, relationship));
  const toOne = relationships.filter(relationship => relationship.kind === 'toOne');
  const toMany = relationships.filter(relationship => relationship.kind === 'toMany');
  const inverse = relationships.filter(relationship => relationship.kind === 'inverse');
  const enums = [...new Map(entity.fields.filter(field => field.fieldIsEnum).map(field => [field.fieldType, field])).values()].map(
    field => ({
      type: field.fieldType,
      values: field.enumValues.map(value => value.name),
    }),
  );
  const hsTypes = new Set(fields.map(field => field.hsType));
  const columnsTuple = items => (items.length === 1 ? items[0] : `(${items.join(', ')})`);
  const variables = ['self', ...toOne.map(relationship => relationship.variable)];
  return {
    type,
    instance: lowerFirst(type),
    json: `${type}Json`,
    dto: `${type}DTO`,
    name: entity.entityInstance,
    apiPath: entity.entityApiUrl,
    alertKey: entity.entityTranslationKey,
    table: entity.entityTableName,
    changelogDate: entity.changelogDate ?? entity.annotations?.changelogDate,
    paginated: Boolean(entity.pagination) && entity.pagination !== 'no',
    withService: Boolean(entity.service) && entity.service !== 'no',
    withDto: entity.dto === 'mapstruct',
    fields,
    relationships,
    toOne,
    toMany,
    inverse,
    enums,
    hsTypes,
    variables,
    /** Pattern that binds only the named variables of a result row. */
    pattern: (...wanted) => columnsTuple(variables.map(variable => (wanted.includes(variable) ? variable : '_'))),
    tuple: columnsTuple,
    functions: {
      fromRow: `from${type}`,
      toRow: `to${type}`,
      merge: `merge${type}`,
      pairs: `${lowerFirst(type)}Pairs`,
      ref: `${lowerFirst(type)}Ref`,
      findAll: `findAll${entity.entityClassPlural === type ? `${type}Rows` : entity.entityClassPlural}`,
      find: `find${type}`,
      insert: `insert${type}`,
      replace: `replace${type}`,
      delete: `delete${type}`,
      sortColumn: `${lowerFirst(type)}SortColumn`,
      server: `${lowerFirst(type)}Server`,
    },
  };
};
