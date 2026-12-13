import pathlib
import sys
import tempfile
import threading
import time
import urllib.error
from unittest.mock import patch

sys.path.insert(0, str(pathlib.Path(__file__).resolve().parents[1] / 'src'))
import swiss_web

def check(fail=False):
    barrier = threading.Barrier(3)
    mutex = threading.Lock()
    active = peak = 0
    calls = []
    received = {}
    progress = []
    client = swiss_web.Client(None, lambda message: None, lambda sent, total: progress.append(sent))
    def presign(route, method):
        assert threading.current_thread() is threading.main_thread()
        return {'data': {'url': 'https://storage.infomaniak.com' + route}}
    client.request = presign
    class Response:
        def __init__(self, number): self.headers = {'ETag': 'part-%s' % number}
        def __enter__(self): return self
        def __exit__(self, *args): pass
    def transport(request, timeout):
        nonlocal active, peak
        number = int(request.full_url.rsplit('/', 1)[-1])
        with mutex:
            active += 1
            peak = max(peak, active)
            calls.append(number)
        try:
            if number <= 3: barrier.wait(timeout=3)
            if fail and number == 2:
                raise urllib.error.URLError('simulated failure')
            data = b''.join(request.data)
            time.sleep(0.003 * (4 - number % 3))
            with mutex: received[number] = data
            return Response(number)
        finally:
            with mutex: active -= 1
    with tempfile.TemporaryDirectory() as temporary:
        path = pathlib.Path(temporary) / 'innocuo.bin'
        payload = bytes(range(256)) * 96 + b'ultima parte'
        path.write_bytes(payload)
        with patch.object(swiss_web, 'CHUNK', 4096), patch.object(swiss_web, 'storage_open', transport):
            if fail:
                try: client.upload_parts(path, '/files/test', len(payload))
                except RuntimeError: pass
                else: raise AssertionError('Failure incorrectly treated as success')
            else:
                result = client.upload_parts(path, '/files/test', len(payload))
                assert b''.join(received[n] for n in sorted(received)) == payload
                assert [item['chunk_index'] for item in result] == list(range(1, 8))
                assert progress == sorted(progress) and progress[-1] == len(payload)
                assert len(calls) == 7
            assert peak == 3

check()
check(fail=True)
print('OK: three concurrent requests, intact content, ordered completion, monotonic progress, failure propagation.')
