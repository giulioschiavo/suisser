import contextlib
import json
import signal
import sys
import time

import swiss_web
import swisstransfer as transfer

protocol = sys.stdout
last_update = 0
started = None
result = None
warnings = []
was_cancelled = False

class UploadCancelled(Exception):
    pass

def emit(kind, **values):
    print(json.dumps(dict(type=kind, **values), ensure_ascii=False), file=protocol, flush=True)

def status(message):
    emit('status', message=message)

def prompt(message, code=False):
    if not code:
        warnings.append(message)
    emit('prompt', message=message, code=code)
    answer = sys.stdin.readline()
    if not answer:
        raise UploadCancelled('Operazione annullata.')
    answer = json.loads(answer)
    if answer.get('cancel'):
        raise UploadCancelled('Operazione annullata.')
    return answer.get('answer', '')

def progress(sent, total):
    global last_update, started
    now = time.monotonic()
    if started is None:
        started = now
    if now - last_update < 0.2 and sent < total:
        return
    last_update = now
    elapsed = max(0.1, now - started)
    emit('progress', sent=sent, total=total, speed=sent / elapsed,
         percent=min(99.9, 100 * sent / max(1, total)))

def upload(path):
    global result
    result = swiss_web.upload(path, transfer.sender_email(), prompt, status, progress)
    emit('uploaded', link=result['link'])
    return result

def cancelled(signum, frame):
    global was_cancelled
    was_cancelled = True
    raise UploadCancelled('Invio annullato.')

signal.signal(signal.SIGTERM, cancelled)
transfer.notify = status
transfer.dialog = prompt
transfer.run_upload = upload
transfer.sys.argv = [sys.argv[0], *sys.argv[1:]]
try:
    # Only structured events go to stdout; ordinary diagnostics go to stderr.
    with contextlib.redirect_stdout(sys.stderr):
        transfer.main()
    emit('complete', link=(result or {}).get('link', ''), percent=100, warnings=warnings)
except Exception as exc:
    if was_cancelled or isinstance(exc, UploadCancelled):
        emit('cancelled', message='Invio annullato da te.')
        sys.exit(130)
    else:
        emit('error', message=str(exc))
        sys.exit(1)
