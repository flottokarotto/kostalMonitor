import { execFileSync } from 'node:child_process';
import { mkdtempSync, readFileSync, rmSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { join, resolve } from 'node:path';

const spec = process.env.OPENAPI_SPEC || '../api/openapi.yaml';
const currentPath = resolve('src/api.generated.ts');
const tempDir = mkdtempSync(join(tmpdir(), 'kostal-api-check-'));
const tempOut = join(tempDir, 'api.generated.ts');
const bin = resolve('node_modules/.bin/openapi-typescript');

try {
  execFileSync(bin, [spec, '-o', tempOut], { stdio: 'inherit' });
  const expected = readFileSync(tempOut, 'utf8');
  const actual = readFileSync(currentPath, 'utf8');

  if (expected !== actual) {
    console.error(
      `ERROR: ${currentPath} is out of sync with ${spec}.\n` +
        'Run `npm run gen:api` (or `make gen-api`) and commit the updated file.'
    );
    process.exitCode = 1;
  } else {
    console.log(`[OK] src/api.generated.ts matches ${spec}`);
  }
} finally {
  rmSync(tempDir, { recursive: true, force: true });
}
