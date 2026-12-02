/**
 * Sample values for the generated specs. They satisfy the validation rules of
 * each field without any randomness, so regenerating gives the same specs.
 */

const clampLength = (text, field) => {
  const min = Number(field.fieldValidateRulesMinlength ?? 0);
  const max = Number(field.fieldValidateRulesMaxlength ?? 255);
  return text.padEnd(min, 'x').slice(0, Math.max(max, 0));
};

const numberWithin = (field, preferred) => {
  const min = field.fieldValidateRulesMin === undefined ? undefined : Number(field.fieldValidateRulesMin);
  const max = field.fieldValidateRulesMax === undefined ? undefined : Number(field.fieldValidateRulesMax);
  let value = preferred;
  if (min !== undefined && value < min) value = min;
  if (max !== undefined && value > max) value = max;
  return value;
};

const base64OfLength = length => Buffer.alloc(length, 'a').toString('base64');

const blobLength = (field, preferred) => {
  const min = Number(field.fieldValidateRulesMinbytes ?? 0);
  const max = Number(field.fieldValidateRulesMaxbytes ?? 1024);
  return Math.min(Math.max(preferred, min), max);
};

/**
 * @param {object} field prepared field (prepareEntity)
 * @param {boolean} updated a second, different value where the rules leave room for one
 * @returns {unknown} a JSON value, or undefined when no valid sample can be derived
 */
export const sampleValue = (field, updated = false) => {
  const source = field.source ?? {};
  if (field.contentTypeOf) return updated ? 'text/plain' : 'application/octet-stream';
  switch (field.kind) {
    case 'String': {
      if (source.fieldValidateRules?.includes('pattern')) {
        const generated = source.generateFakeDataFromPattern?.();
        return generated && generated.length > 0 ? generated : undefined;
      }
      return clampLength(updated ? `changed ${field.jsonName}` : `${field.jsonName} sample`, source);
    }
    case 'TextBlob':
      return updated ? 'changed text' : 'sample text';
    case 'Integer':
    case 'Long':
      return numberWithin(source, updated ? 2 : 1);
    case 'BigDecimal':
    case 'Float':
    case 'Double':
      return numberWithin(source, updated ? 2.5 : 1.5);
    case 'Boolean':
      return !updated;
    case 'LocalDate':
      return updated ? '2024-02-29' : '2024-01-15';
    case 'Instant':
    case 'ZonedDateTime':
      return updated ? '2024-02-29T12:00:00Z' : '2024-01-15T10:30:00Z';
    case 'Duration':
      return updated ? 'PT2H' : 'PT1H30M';
    case 'LocalTime':
      return updated ? '12:00:00' : '10:30:00';
    case 'UUID':
      return updated ? '123e4567-e89b-12d3-a456-426614174001' : '123e4567-e89b-12d3-a456-426614174000';
    case 'Enum': {
      const values = source.enumValues?.map(value => value.name) ?? [];
      return values[updated ? values.length - 1 : 0];
    }
    case 'Blob':
      return base64OfLength(blobLength(source, updated ? 6 : 5));
    default:
      return undefined;
  }
};
