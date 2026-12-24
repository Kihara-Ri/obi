// 仅从本机版发布目录加载 Python 源码与 SQLite，避免测试意外引用宿主机的 server 包。
import assert from 'node:assert/strict';
import {readFileSync} from 'node:fs';
import {dirname, join} from 'node:path';
import {fileURLToPath} from 'node:url';
import {loadPyodide} from 'pyodide';

const local = fileURLToPath(new URL('../../dist-local/local/', import.meta.url));
const sources = JSON.parse(readFileSync(join(local, 'app.json'), 'utf8'));
assert.equal(sources['app.py'], undefined);
const py = await loadPyodide({indexURL: join(local, 'pyodide')});
await py.loadPackage('sqlite3');
for (const [path, text] of Object.entries(sources)) {
  py.FS.mkdirTree(dirname('/app/' + path));
  py.FS.writeFile('/app/' + path, text);
}
py.runPython(`
import json, sys
sys.path.insert(0, '/app')
from server.local_entry import Engine, install_browser_runtime
install_browser_runtime(None)
engine = Engine('/empty', seed=False)
code, headers, body = engine.handle('GET', '/api/state', '{}', b'')
assert code == 200 and json.loads(body)['records'] == [], code
`);
console.log('本机发布目录在 Pyodide 中成功启动并读取空账本');
