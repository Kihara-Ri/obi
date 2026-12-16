"""Optional offline smoke: python3 tests/codex_device_smoke.py (requires Codex app-server)."""
import io
import json
import os
from pathlib import Path
import subprocess
import sys
import tempfile
import threading
import unittest
from contextlib import redirect_stdout
from unittest.mock import patch

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
from device_fixture import DeviceFixture
from tools import obi_codex
from tools.seed_samples import RECORDS


class Sample(DeviceFixture, unittest.TestCase):
    def runTest(self):
        def approve(seconds):
            self.now += seconds
            self.handle = output.getvalue().split('#device=')[1].splitlines()[0]
            self.decide('once')

        with patch('http.client.HTTPSConnection', self.connection), patch('time.sleep', approve):
            with redirect_stdout(io.StringIO()) as output:
                self.mac.login()
            self.sample_catalog()
            obi_codex.serve(self.mac)


def check(folder):
    env = dict(HOME=folder, CODEX_HOME=folder, PATH=os.environ['PATH'])
    subprocess.run(['codex', 'mcp', 'add', 'obi-wanted', '--', sys.executable, str(Path(__file__).resolve()),
                    '--sample'], cwd=folder, env=env, check=True, stdout=subprocess.DEVNULL)
    proc = subprocess.Popen(['codex', 'app-server'], cwd=folder, env=env, stdin=subprocess.PIPE,
                            stdout=subprocess.PIPE, stderr=subprocess.DEVNULL, text=True)
    timeout = threading.Timer(45, proc.kill)
    timeout.start()

    def send(method, params, rid=None):
        request = dict(jsonrpc='2.0', method=method, params=params)
        if rid is not None:
            request['id'] = rid
        print(json.dumps(request), file=proc.stdin, flush=True)
        if rid is None:
            return
        for line in proc.stdout:
            reply = json.loads(line)
            if reply.get('id') == rid:
                if 'error' in reply:
                    raise RuntimeError(f'{method} failed ({reply["error"]["code"]})')
                return reply['result']
        raise RuntimeError(f'{method} failed or timed out')

    try:
        send('initialize', {'clientInfo': {'name': 'obi_test', 'version': '1.0'},
                            'capabilities': {'experimentalApi': True}}, 1)
        send('initialized', {})
        server = next(s for s in send('mcpServerStatus/list', {}, 2)['data'] if s['name'] == 'obi-wanted')
        assert set(server['tools']) == set(obi_codex.TOOLS)
        print('Codex stdio discovery OK', flush=True)
        tid = send('thread/start', {'ephemeral': True, 'cwd': folder}, 3)['thread']['id']

        def call(rid, name, **args):
            result = send('mcpServer/tool/call', dict(threadId=tid, server='obi-wanted', tool=name, arguments=args), rid)
            assert not result.get('isError')
            return result['structuredContent']

        album = {k: RECORDS[0][1][k] for k in ('artist', 'title')}
        before = call(4, 'list_wanted', q=album['title'])
        assert not before['items']
        candidate = call(7, 'resolve_albums', items=[album])['results'][0]['candidate']
        plan = call(8, 'prepare_wanted', target={'kind': 'mine'}, revision=before['revision'], candidates=[candidate])
        added = call(5, 'add_wanted', plan=plan['plan'])
        assert added['added'][0]['source'] == 'musicbrainz'
        assert call(6, 'list_wanted', q=album['title'])['items'] == added['added']
        print('Codex list → add → read back OK')
    finally:
        timeout.cancel()
        proc.terminate()
        proc.wait(timeout=5)


if __name__ == '__main__':
    if sys.argv[1:] == ['--sample']:
        Sample().debug()
    else:
        with tempfile.TemporaryDirectory() as folder:
            check(folder)
