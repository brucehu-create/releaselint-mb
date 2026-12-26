#!/usr/bin/env node
import { lint } from './_build/js/release/build/lint.js';

const usage = [
  'Usage: node cli.mjs [--json | --help] < paths.txt',
  'PowerShell: cmd.exe /d /c "node cli.mjs --json < paths.txt"',
  'Input: UTF-8, one relative file path per line.',
  'Exit: 0 clean, 1 findings, 2 usage or input error.',
].join('\n');

// JSON quoting covers C0 controls. Also escape C1, line breaks and bidi
// controls so a path cannot change the appearance of another diagnostic.
function printable(value) {
  return JSON.stringify(value).replace(
    /[\u007f-\u009f\u061c\u200e\u200f\u2028-\u202e\u2066-\u2069]/g,
    char => '\\u' + char.charCodeAt(0).toString(16).padStart(4, '0'),
  );
}

function render({ entries, findings }) {
  const paths = new Map(entries.map(({ line, path }) => [line, path]));
  const location = line => 'line ' + line + ' ' + printable(paths.get(line));
  const lines = findings.map(finding => {
    const { line, component, related_line, code, message, suggestion } = finding;
    const part = component ? ', component ' + component : '';
    const related = related_line == null ? '' : ' (see ' + location(related_line) + ')';
    return location(line) + part + ' [' + code + ']' + related + '\n  '
      + printable(message).slice(1, -1) + '\n  Suggestion: ' + printable(suggestion).slice(1, -1);
  });
  lines.push('Paths: ' + entries.length + ' | Findings: ' + findings.length);
  return lines.join('\n');
}

async function main(args) {
  if (args.length > 1 || (args.length && !['--help', '--json'].includes(args[0]))) {
    console.error(usage);
    return 2;
  }
  if (args[0] === '--help') {
    console.log(usage);
    return 0;
  }

  let manifest;
  try {
    const chunks = [];
    for await (const chunk of process.stdin) chunks.push(chunk);
    manifest = new TextDecoder('utf-8', { fatal: true }).decode(Buffer.concat(chunks));
  } catch {
    console.error('Cannot read stdin as UTF-8. Check the input encoding.');
    return 2;
  }

  const report = JSON.parse(lint(manifest));
  console.log(args[0] === '--json' ? printable(report) : render(report));
  return report.findings.length === 0 ? 0 : 1;
}

process.exitCode = await main(process.argv.slice(2));
