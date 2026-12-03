import { readFileSync, writeFileSync } from 'node:fs';
import ELK from '../../../packages/elk/tool/validation/node_modules/elkjs/lib/elk.bundled.js';
import elkPackage from '../../../packages/elk/tool/validation/node_modules/elkjs/package.json' with { type: 'json' };
import ELK12 from '../../../packages/elk/tool/validation/node_modules/elkjs-0-12/lib/elk.bundled.js';
import elk12Package from '../../../packages/elk/tool/validation/node_modules/elkjs-0-12/package.json' with { type: 'json' };

const [inputPath, outputPath] = process.argv.slice(2);
if (!inputPath || !outputPath) {
  throw new Error('usage: node generate_elk_reference.mjs INPUT OUTPUT');
}

const elk = new ELK();
const elk12 = new ELK12();
const inputs = JSON.parse(readFileSync(inputPath, 'utf8'));
async function optionIds(engine) {
  return new Set(
    (await engine.knownLayoutOptions()).flatMap(({ id }) => [
      id,
      id.startsWith('org.eclipse.elk.')
        ? `elk.${id.slice('org.eclipse.elk.'.length)}`
        : id,
    ]),
  );
}

function validateLayoutOptions(element, path, knownOptionIds) {
  if (element == null || typeof element !== 'object') return;
  const options = element.layoutOptions;
  if (options != null) {
    if (typeof options !== 'object' || Array.isArray(options)) {
      throw new Error(`${path}.layoutOptions must be an object`);
    }
    for (const key of Object.keys(options)) {
      if (!knownOptionIds.has(key)) {
        throw new Error(`Unknown elkjs layout option "${key}" at ${path}.layoutOptions`);
      }
    }
  }
  for (const collection of ['children', 'ports', 'edges', 'labels']) {
    const values = element[collection];
    if (values == null) continue;
    if (!Array.isArray(values)) {
      throw new Error(`${path}.${collection} must be an array`);
    }
    values.forEach((value, index) =>
      validateLayoutOptions(value, `${path}.${collection}[${index}]`, knownOptionIds),
    );
  }
}

const legacyOptions = await optionIds(elk);
const portOptions = await optionIds(elk12);
const snapshots = {};
for (const [index, entry] of inputs.entries()) {
  // Retain the published layered gallery's historical reference version.
  const legacy = entry.input.layoutOptions['elk.algorithm'] === 'layered';
  const engine = legacy ? elk : elk12;
  const version = legacy ? elkPackage.version : elk12Package.version;
  validateLayoutOptions(entry.input, `inputs[${index}].input`, legacy ? legacyOptions : portOptions);

  try {
    snapshots[entry.title] = {
      version,
      input: entry.input,
      output: await engine.layout(structuredClone(entry.input)),
    };
  } catch (error) {
    snapshots[entry.title] = {
      version,
      input: entry.input,
      error: String(error?.message ?? error),
    };
  }
}
writeFileSync(outputPath, JSON.stringify(snapshots));
console.log(`Generated ${Object.keys(snapshots).length} elkjs snapshots (layered ${elkPackage.version}, other providers ${elk12Package.version}).`);
