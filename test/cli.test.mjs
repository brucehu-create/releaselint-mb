import assert from 'node:assert/strict';
import { spawnSync } from 'node:child_process';
import { readFileSync } from 'node:fs';
import { fileURLToPath } from 'node:url';
import test from 'node:test';

const root = fileURLToPath(new URL('../', import.meta.url));
const design = readFileSync(new URL('../DESIGN.md', import.meta.url), 'utf8');

function run(input, args = ['--json']) {
  const result = spawnSync(process.execPath, [
    '--permission', '--allow-fs-read=' + root, 'cli.mjs', ...args,
  ], {
    cwd: root, input, encoding: 'utf8', timeout: 10_000, windowsHide: true,
    env: process.platform === 'win32' ? { SystemRoot: process.env.SystemRoot } : {},
  });
  assert.ifError(result.error);
  assert.equal(result.signal, null);
  return result;
}

function report(input, exit) {
  const result = run(input);
  assert.equal(result.status, exit, result.stderr);
  assert.equal(result.stderr, '');
  return JSON.parse(result.stdout);
}

// The table is the source of the manifests. Keep the expected relationships
// independent so a change to an example cannot silently change its oracle.
const expected = [
  [],
  [['DUPLICATE', 3, 1]],
  [['COLLISION', 2, 1]],
  [['TRAILING', 2, null], ['COLLISION', 2, 1]],
  [['DEVICE', 1, null], ['DEVICE', 2, null]],
  [['FORBIDDEN', 1, null], ['FORBIDDEN', 2, null]],
  [['ROOTED', 1, null], ['DRIVE', 2, null], ['DOT_SEGMENT', 3, null],
   ['EMPTY_COMPONENT', 4, null], ['DOT_SEGMENT', 5, null]],
  [['FILE_PARENT', 2, 1]],
  [['FILE_PARENT', 1, 2]],
  [],
  [['TRAILING', 2, null]],
];
const cases = [...design.matchAll(/^\|\s*(\d+)\s*\|\s*\x60(\[.*?\])\x60\s*\|[^\r\n]*?\|\s*([012])\s*\|[ \t]*\r?$/gm)];
assert.equal(cases.length, expected.length, 'Missing or extra acceptance rows in DESIGN.md');

for (const [index, [, id, input, exit]] of cases.entries()) {
  test('DESIGN.md case ' + id, () => {
    assert.equal(Number(id), index + 1);
    const lines = JSON.parse(input);
    const { entries, findings } = report(lines.join('\n'), Number(exit));
    assert.deepEqual(entries.map(({ line, path }) => [line, path]),
      lines.flatMap((path, i) => path === '' ? [] : [[i + 1, path]]));
    assert.deepEqual(findings.map(({ code, line, related_line }) => [code, line, related_line]),
      expected[index]);
    for (const entry of entries) {
      assert.ok(entry.key === null || typeof entry.key === 'string');
    }
    for (const finding of findings) {
      assert.ok(Number.isInteger(finding.component) && finding.component >= 0);
      assert.ok(finding.message.trim());
      assert.ok(finding.suggestion.trim());
    }
  });
}

test('LF, CRLF and a leading UTF-8 BOM preserve the same path records', () => {
  const manifest = '文档/Guide.md\n\n文档/guide.md\n';
  const plain = report(manifest, 1);
  assert.equal(plain.entries[0].path, '文档/Guide.md');
  assert.deepEqual(report('\ufeff' + manifest.replaceAll('\n', '\r\n'), 1), plain);
});

test('invalid UTF-8 stops processing before any report is printed', () => {
  const result = run(Buffer.from([0x61, 0x0a, 0xc3, 0x28]));
  assert.equal(result.status, 2);
  assert.equal(result.stdout, '');
  assert.match(result.stderr, /UTF-8/);
});

test('unknown and conflicting arguments are usage errors', () => {
  for (const args of [['--other'], ['--json', '--help'], ['paths.txt']]) {
    const result = run('', args);
    assert.equal(result.status, 2);
    assert.equal(result.stdout, '');
    assert.match(result.stderr, /Usage/);
  }
});

test('help succeeds without a manifest', () => {
  const result = run('', ['--help']);
  assert.equal(result.status, 0);
  assert.match(result.stdout, /--json/);
  assert.equal(result.stderr, '');
});

test('both formats agree on the findings, related paths and advice', () => {
  const input = 'docs/Guide.md\n\ndocs/guide.md\nassets/NUL.txt';
  const json = report(input, 1);
  const text = run(input, []);
  assert.equal(text.status, 1);
  assert.equal(text.stderr, '');
  assert.deepEqual([...text.stdout.matchAll(/\[([A-Z_]+)\]/g)].map(match => match[1]),
    json.findings.map(finding => finding.code));
  assert.ok(text.stdout.includes('line 3 "docs/guide.md"'));
  assert.ok(text.stdout.includes('see line 1 "docs/Guide.md"'));
  assert.ok(text.stdout.includes('line 4 "assets/NUL.txt", component 2'));
  for (const finding of json.findings) {
    assert.ok(text.stdout.includes('Suggestion: ' + JSON.stringify(finding.suggestion).slice(1, -1)));
  }
});

test('escape terminal controls in both modes while preserving the original path', () => {
  const path = 'a/\x1b[31m\u009b\u202e"bad?.txt';
  for (const args of [[], ['--json']]) {
    const result = run(path, args);
    assert.equal(result.status, 1);
    assert.doesNotMatch(result.stdout, /[\x00-\x09\x0b-\x1f\x7f-\x9f\u202e]/);
    assert.ok(result.stdout.includes('\\u001b[31m\\u009b\\u202e\\"bad?.txt'));
    if (args.length) assert.equal(JSON.parse(result.stdout).entries[0].path, path);
  }
});

test('empty input is a clean manifest', () => {
  assert.deepEqual(report('', 0), { entries: [], findings: [] });
  const text = run('\n\n', []);
  assert.equal(text.status, 0);
  assert.match(text.stdout, /Paths: 0 \| Findings: 0/);
});

test('the two shipped manifests reproduce the documented examples', () => {
  const example = name => readFileSync(new URL('../examples/' + name + '.txt', import.meta.url));
  const clean = report(example('clean'), 0);
  assert.equal(clean.entries.length, 7);
  assert.deepEqual(clean.findings, []);
  const { entries, findings } = report(example('problems'), 1);
  assert.equal(entries.length, 12);
  assert.equal(entries.find(entry => entry.line === 12).key, null);
  assert.deepEqual(findings.map(({ code, line, related_line }) => [code, line, related_line]), [
    ['COLLISION', 3, 1], ['DEVICE', 4, null], ['DUPLICATE', 8, 7],
    ['TRAILING', 9, null], ['FORBIDDEN', 10, null], ['EMPTY_COMPONENT', 11, null],
    ['DOT_SEGMENT', 12, null], ['COLLISION', 13, 9], ['FILE_PARENT', 6, 5],
  ]);
});
