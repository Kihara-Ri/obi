import assert from 'node:assert/strict';
import {mkdirSync, mkdtempSync, readdirSync, rmSync, symlinkSync, writeFileSync} from 'node:fs';
import {createRequire} from 'node:module';
import {tmpdir} from 'node:os';
import {dirname, join} from 'node:path';
import {fileURLToPath} from 'node:url';
import ts from 'typescript';

export const source = fileURLToPath(new URL('../../src/', import.meta.url));
// One compiler program for the test run, using the real source dependency graph.
const entries = ['core/stock-lots.ts', 'core/batch-purchases.ts', 'core/rates.ts', 'core/album-engine-mount.ts', 'core/published-album.ts', 'core/gallery-motion.ts',
  'components/GalleryRoamingControls.tsx', 'components/useGalleryRoaming.ts', 'core/gallery.ts', 'core/digital-twins.ts',
  'core/album-model-assets.ts', 'core/album-packaging.ts', 'core/record-metadata.ts', 'core/photo-transfer.ts', 'forms/record/buildPayload.ts', 'components/CopyEditionFields.tsx',
  'core/copy-edition.ts', 'components/TwinControls.tsx',
  'core/album-entity.ts', 'core/gallery-zoom.ts', 'core/release-metadata.ts', 'core/release-group.ts', 'components/Tracklist.tsx',
  'components/ui/index.ts', 'core/download.ts', 'core/shop-groups.ts', 'core/useSessionState.ts', 'core/lookup.ts', 'core/lookup-text.ts', 'core/state-sync.ts', 'core/whats-new.ts', 'core/backup-file.ts', 'core/modules.ts', 'core/page-motion.ts', 'core/queue-order.ts', 'core/sale-progress.ts', 'core/ledger.ts', 'core/copy-history.ts', 'components/ui/photoSave.ts', 'core/work-ownership.ts',
  'core/album-back.ts', 'components/AlbumBackCover.tsx', 'components/GalleryFocusCaption.tsx', 'core/reservations.ts',
  'core/price-list.ts', 'core/notice.ts', 'core/pdf-pages.ts', 'core/list-ink.ts', 'core/release-flow.ts', 'core/record-requirements.ts', 'core/release-fields.ts', 'core/release-merge.ts', 'core/audit-via.ts', 'components/McpSettings/scopes.ts', 'core/reserve-sections.ts',];

export function compileSources() {
  const output = mkdtempSync(join(tmpdir(), 'obi-web-tests-'));
  try {
    const program = ts.createProgram(entries.map(file => join(source, file)), {
      target: ts.ScriptTarget.ES2022, module: ts.ModuleKind.CommonJS,
      moduleResolution: ts.ModuleResolutionKind.Node10, jsx: ts.JsxEmit.ReactJSX,
      strict: true, skipLibCheck: true, types: [], esModuleInterop: true,
      rootDir: source, outDir: output,
    });
    const diagnostics = ts.getPreEmitDiagnostics(program);
    assert.equal(diagnostics.length, 0, ts.formatDiagnosticsWithColorAndContext(diagnostics, {
      getCurrentDirectory: () => source, getCanonicalFileName: name => name, getNewLine: () => '\n',
    }));
    assert.equal(program.emit().emitSkipped, false);
    // 组件自带样式（import './X.css'）：node 里不需要样式，在输出目录放同名空文件让 require 能解析
    for (const entry of readdirSync(source, {recursive: true, withFileTypes: true})) {
      if (!entry.isFile() || !entry.name.endsWith('.css')) continue;
      const rel = join(entry.parentPath.slice(source.length), entry.name);
      mkdirSync(dirname(join(output, rel)), {recursive: true});
      writeFileSync(join(output, rel), '');
    }
    writeFileSync(join(output, 'package.json'), '{"type":"commonjs"}');
    symlinkSync(fileURLToPath(new URL('../../node_modules', import.meta.url)), join(output, 'node_modules'), 'dir');
    return output;
  } catch (error) {rmSync(output, {recursive: true, force: true}); throw error;}
}
let localOutput;
export function compiledSources() {
  const output = process.env.OBI_TEST_COMPILED || (localOutput ??= compileSources());
  const require = createRequire(import.meta.url);
  return {output, source, require};
}
process.once('exit', () => {if (localOutput) rmSync(localOutput, {recursive: true, force: true});});
