"""Download worker: structured progress, isolated destination, no overwrite."""
import datetime
import json
import os
from pathlib import Path, PurePosixPath
import re
import signal
import sys
import tempfile
import time
import urllib.parse
import urllib.request

from swiss_web import Client, valid_id, valid_link, valid_storage_url, storage_open

def emit(kind, **data):
    print(json.dumps(dict(type=kind, **data), ensure_ascii=False), flush=True)

def prompt(message, code=False):
    emit('prompt', message=message)
    line = sys.stdin.readline()
    answer = json.loads(line) if line else {}
    if answer.get('cancel') or not line:
        raise RuntimeError('Download annullato.')
    return answer.get('answer', '')

def relative_path(name):
    name = str(name).replace('\\', '/')
    if name.startswith('/') or '\x00' in name or re.match(r'^[A-Za-z]:', name):
        raise RuntimeError('Il trasferimento contiene un nome di file non sicuro.')
    path = PurePosixPath(name)
    if not path.parts or any(part in ('..', '.', '') for part in path.parts):
        raise RuntimeError('Il trasferimento contiene un percorso non valido.')
    return Path(*path.parts)

def download(link, destination=None):
    if not valid_link(link):
        raise RuntimeError('Inserisci un link SwissTransfer valido, https://www.swisstransfer.com/d/… oppure /dl/…')
    identifier = valid_id(urllib.parse.urlsplit(link).path.strip('/').split('/')[-1])
    client = Client(prompt, lambda message: emit('status', message=message))
    route = '/dl/' + identifier
    emit('status', message='Lettura del trasferimento…')
    legacy = None
    # /d and /dl identify different backends. Also recover links rewritten by older app versions.
    try:
        page = client.request(route)
    except RuntimeError as exc:
        if 'HTTP 404' not in str(exc):
            raise
        legacy = client.request('/api/links/' + identifier).get('data', {})
        host = legacy.get('downloadHost', '')
        if not re.fullmatch(r'[A-Za-z0-9-]+\.swisstransfer\.com', host):
            raise RuntimeError('Server di download SwissTransfer non valido.')
        container = legacy.get('container', {})
        if container.get('needPassword'):
            raise RuntimeError('Questo link usa il formato precedente ed è protetto da password. Aprilo sul sito SwissTransfer.')
        old_files = container.get('files', [])
        files = [{'id': f.get('UUID'), 'size': f.get('fileSizeInBytes'),
                  'path': f.get('path') or f.get('fileName')} for f in old_files]
        page = {'component': 'link/show', 'props': {'transfer': {
            'title': files[0]['path'] if len(files) == 1 else 'Trasferimento', 'files': files}}}
    if page.get('component') == 'link/password':
        password = prompt('Questo trasferimento è protetto. Inserisci la password.')
        client.version = page.get('version', '')
        page = client.request(route, 'POST', {'password': password}, inertia=True)
        if page.get('component') == 'link/password':
            raise RuntimeError('Password non corretta.')
    for attempt in range(120):
        if page.get('component') != 'errors/transfer/waiting-for-antivirus':
            break
        emit('status', message='Controllo antivirus di SwissTransfer in corso…')
        time.sleep(5)
        page = client.request(route)
    messages = {
        'errors/transfer/not-found': 'Trasferimento non trovato o scaduto.',
        'errors/transfer/unavailable': 'Trasferimento non disponibile o limite download raggiunto.',
        'errors/transfer/infected': 'SwissTransfer ha bloccato il file per motivi di sicurezza.',
        'errors/transfer/country-blocked': 'Trasferimento non disponibile da questo paese.'}
    if page.get('component') != 'link/show':
        raise RuntimeError(messages.get(page.get('component'), 'SwissTransfer non ha reso disponibile il download.'))
    transfer = page.get('props', {}).get('transfer', {})
    files = transfer.get('files', [])
    if not files or any(not isinstance(f.get('size'), int) or f['size'] < 0 for f in files):
        raise RuntimeError('Elenco dei file non valido.')
    total = sum(f['size'] for f in files)
    planned = [relative_path(f.get('path', '')) for f in files]
    if len({str(p).casefold() for p in planned}) != len(planned):
        raise RuntimeError('Il trasferimento contiene nomi duplicati.')
    root = Path(destination) if destination else Path.home() / 'Downloads/Suisser'
    root.mkdir(parents=True, exist_ok=True)
    title = re.sub(r'[^\w .()-]', '_', str(transfer.get('title') or 'Trasferimento'))[:70].strip(' .') or 'Trasferimento'
    folder = Path(tempfile.mkdtemp(prefix=title + ' - ', dir=root))
    emit('destination', folder=str(folder), title=str(transfer.get('title') or 'Trasferimento'), count=len(files), total=total)
    received = 0
    started = time.monotonic()
    last = 0
    for index, (remote, relative) in enumerate(zip(files, planned)):
        emit('status', message='Download %s di %s: %s' % (index + 1, len(files), relative.name))
        file_id = valid_id(remote.get('id'))
        if legacy is not None:
            target_url = 'https://' + legacy['downloadHost'] + '/api/download/' + identifier + '/' + file_id
        else:
            result = client.request('/api/1/links/' + identifier + '/files/' + file_id)
            target_url = result.get('data', {}).get('url', '')
        parsed = urllib.parse.urlsplit(target_url)
        if not valid_storage_url(target_url):
            raise RuntimeError('SwissTransfer ha restituito un indirizzo di download non sicuro.')
        final = folder / relative
        final.parent.mkdir(parents=True, exist_ok=True)
        partial = final.with_name(final.name + '.swiss-part')
        amount = 0
        try:
            # No cookies or session headers are forwarded to the storage server.
            headers = {'User-Agent': 'Suisser/2.0'}
            if legacy is not None:
                headers['Referer'] = 'https://www.swisstransfer.com/'
            request = urllib.request.Request(target_url, headers=headers)
            with storage_open(request, timeout=120) as response, partial.open('xb') as stream:
                while True:
                    block = response.read(65536)
                    if not block:
                        break
                    stream.write(block)
                    amount += len(block)
                    received += len(block)
                    if amount > remote['size']:
                        raise RuntimeError('La dimensione ricevuta non corrisponde al file dichiarato.')
                    now = time.monotonic()
                    if now - last >= 0.2 or received >= total:
                        emit('progress', sent=received, total=total,
                             percent=min(99.9, 100 * received / max(1, total)),
                             speed=received / max(0.1, now - started))
                        last = now
            if amount != remote['size']:
                raise RuntimeError('Download incompleto: il file ricevuto ha una dimensione diversa da quella attesa.')
            # A unique destination prevents overwriting any existing user file.
            if final.exists():
                raise RuntimeError('Un file con lo stesso nome esiste già nella destinazione.')
            partial.rename(final)
        except BaseException:
            partial.unlink(missing_ok=True)
            raise
    emit('complete', folder=str(folder), count=len(files), percent=100)
    return folder

if __name__ == '__main__':
    def stop(signum, frame):
        raise RuntimeError('Download annullato. Gli eventuali file già completati restano nella cartella di destinazione.')
    signal.signal(signal.SIGTERM, stop)
    try:
        download(sys.argv[1], sys.argv[2] if len(sys.argv) > 2 else None)
    except Exception as exc:
        emit('error', message=str(exc))
        sys.exit(1)
