/**
 * Needle editing for Haskell sources.
 *
 * Fourmolu puts a blank line between code and a trailing comment, and it sorts
 * imports. These helpers insert above that gap, and keep import blocks sorted,
 * so generated files stay formatted.
 */

const needleLineIndex = (lines, needle, file) => {
  const index = lines.findIndex(line => line.includes(`jhipster-needle-${needle}`));
  if (index === -1) {
    throw new Error(
      `Needle jhipster-needle-${needle} not found in ${file}. Restore the needle comment to let the generator register entities.`,
    );
  }
  return index;
};

/** Index one past the last line with content above the needle. */
const insertionPoint = (lines, needleIndex) => {
  let index = needleIndex;
  while (index > 0 && lines[index - 1].trim() === '') index--;
  return index;
};

/**
 * Adds a line after the last line of code above the needle, unless it is already in the file.
 * @param {string} needle needle name without the jhipster-needle- prefix
 * @param {string} line
 */
export const addAboveNeedle = (needle, line) => (content, file) => {
  const lines = content.split('\n');
  if (lines.some(existing => existing.trim() === line.trim())) return content;
  const at = insertionPoint(lines, needleLineIndex(lines, needle, file));
  lines.splice(at, 0, line);
  return lines.join('\n');
};

const importedModule = line => line.replace(/^import\s+(qualified\s+)?/, '').split(/\s/)[0];

/**
 * Adds an import to the import block above the needle and sorts the block by module name.
 * @param {string} needle
 * @param {string} importLine
 */
export const addImportAboveNeedle = (needle, importLine) => (content, file) => {
  const lines = content.split('\n');
  if (lines.some(existing => existing.trim() === importLine.trim())) return content;
  const end = insertionPoint(lines, needleLineIndex(lines, needle, file));
  let start = end;
  while (start > 0 && lines[start - 1].startsWith('import ')) start--;
  const block = [...lines.slice(start, end), importLine].sort((a, b) => {
    const left = importedModule(a);
    const right = importedModule(b);
    if (left === right) return 0;
    return left < right ? -1 : 1;
  });
  lines.splice(start, end - start, ...block);
  return lines.join('\n');
};
