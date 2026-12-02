import { describe, expect, it } from 'vitest';

import { FIELD_TYPES, hsName, hsString, importNames } from './haskell.js';

describe('hsName', () => {
  it('keeps ordinary names', () => {
    expect(hsName('firstName')).toBe('firstName');
  });

  it('escapes Haskell keywords', () => {
    expect(hsName('type')).toBe('type_');
    expect(hsName('data')).toBe('data_');
  });
});

describe('hsString', () => {
  it('escapes backslashes and quotes', () => {
    expect(hsString('^[^@\\s]+"$')).toBe('"^[^@\\\\s]+\\"$"');
  });
});

describe('importNames', () => {
  it('orders names like Fourmolu: upper case first, operators last, no duplicates', () => {
    expect(importNames(['object', '(.=)', 'ToJSON (..)', 'FromJSON (..)', 'object', '(.:?)'])).toBe(
      'FromJSON (..), ToJSON (..), object, (.:?), (.=)',
    );
  });
});

describe('FIELD_TYPES', () => {
  it('maps every JDL field type', () => {
    expect(Object.fromEntries(Object.entries(FIELD_TYPES).map(([type, { hs, sql }]) => [type, `${hs} / ${sql}`]))).toMatchInlineSnapshot(`
      {
        "BigDecimal": "Scientific / numeric(21,2)",
        "Blob": "ByteString / bytea",
        "Boolean": "Bool / boolean",
        "Double": "Double / double precision",
        "Duration": "Duration / bigint",
        "Enum": "the enum type / varchar(255)",
        "Float": "Float / real",
        "Instant": "UTCTime / timestamptz",
        "Integer": "Int32 / integer",
        "LocalDate": "Day / date",
        "LocalTime": "TimeOfDay / time",
        "Long": "Int64 / bigint",
        "String": "Text / varchar(255)",
        "TextBlob": "Text / text",
        "UUID": "UUID / uuid",
        "ZonedDateTime": "UTCTime / timestamptz",
      }
    `);
  });
});
