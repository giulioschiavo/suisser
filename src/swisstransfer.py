#!/usr/bin/env python3
import csv, datetime, fcntl, os, pathlib, subprocess, sys, tempfile

HOME = pathlib.Path.home()
ROOT = pathlib.Path(os.environ.get('SUISSER_DATA_DIR', HOME / 'Library/Application Support/SwissTransfer/Dati'))
HISTORY = ROOT / 'Storico Trasferimenti.csv'
def sender_email():
    import json, re
    try:
        value = json.loads((ROOT / 'Settings.json').read_text()).get('sender_email', '')
    except (OSError, ValueError):
        value = ''
    if not isinstance(value, str) or not re.fullmatch(r'[^\s@]+@[^\s@]+\.[^\s@]+', value):
        raise RuntimeError('Configura l’email mittente dal menu di Suisser prima di inviare.')
    return value

def apple(script, *args):
    return subprocess.run(['/usr/bin/osascript', '-e', script, *args], capture_output=True, text=True)

def notify(message):
    apple('on run argv\ndisplay notification (item 1 of argv) with title "Suisser"\nend run', message)

def dialog(message, code=False):
    script = ('on run argv\nset r to display dialog (item 1 of argv) with title "Suisser" '
              + ('default answer "" with hidden answer ' if code else '')
              + 'buttons {"Annulla", "OK"} default button "OK" cancel button "Annulla"\n'
              + ('return text returned of r\n' if code else '') + 'end run')
    result = apple(script, message)
    if result.returncode:
        raise RuntimeError('Operazione annullata o finestra non disponibile.')
    return result.stdout.strip()

def init_history():
    ROOT.mkdir(parents=True, exist_ok=True)
    with HISTORY.open('a+', encoding='utf-8-sig', newline='') as f:
        fcntl.flock(f, fcntl.LOCK_EX)
        f.seek(0, 2)
        if f.tell() == 0:
            csv.writer(f, delimiter=';').writerow(['Data e ora', 'Nome file', 'Link', 'Scadenza indicativa', 'Stato'])

def run_upload(path):
    import swiss_web
    return swiss_web.upload(path, sender_email(), dialog, lambda message: print(message, flush=True))

def main():
    init_history()
    if sys.argv[1:] == ['--history']:
        subprocess.run(['/usr/bin/open', str(HISTORY)], check=True)
        return
    paths = [pathlib.Path(os.path.abspath(p)) for p in sys.argv[1:]]
    if not paths or any(not p.exists() for p in paths):
        raise RuntimeError('Seleziona file o cartelle esistenti nel Finder.')
    lock = (ROOT / '.upload.lock').open('w')
    try:
        fcntl.flock(lock, fcntl.LOCK_EX | fcntl.LOCK_NB)
    except BlockingIOError:
        raise RuntimeError('È già in corso un invio SwissTransfer. Attendi che termini.')
    with tempfile.TemporaryDirectory(prefix='Suisser-') as temp:
        upload = paths[0]
        if len(paths) > 1 or paths[0].is_dir():
            if len({p.name.casefold() for p in paths}) != len(paths):
                raise RuntimeError('La selezione contiene nomi uguali. Rinominali o seleziona la cartella che li contiene.')
            stage = pathlib.Path(temp) / 'Selezione'
            stage.mkdir()
            notify('Preparazione di un unico ZIP per ' + str(len(paths)) + ' elementi.')
            for p in paths:
                subprocess.run(['/usr/bin/ditto', str(p), str(stage / p.name)], check=True)
            upload = pathlib.Path(temp) / 'Selezione Suisser.zip'
            subprocess.run(['/usr/bin/ditto', '-c', '-k', '--sequesterRsrc', '--keepParent', str(stage), str(upload)], check=True)
        notify('Invio in corso. Potrebbe essere richiesto un codice email.')
        transfer = run_upload(upload)
        link = transfer['link']
        now = datetime.datetime.now().astimezone()
        # Prevent spreadsheet formula interpretation while preserving CSV quoting.
        names = ' | '.join(p.name for p in paths)
        if names.startswith(('=', '+', '-', '@', '\t', '\r', '\n')):
            names = "'" + names
        log_error = None
        try:
            with HISTORY.open('a', encoding='utf-8', newline='') as f:
                fcntl.flock(f, fcntl.LOCK_EX)
                csv.writer(f, delimiter=';').writerow([now.isoformat(timespec='seconds'), names, link,
                    datetime.datetime.fromtimestamp(transfer['expires_at']).astimezone().isoformat(timespec='seconds'), 'Riuscito; 15 giorni; max 250 download'])
                f.flush()
                os.fsync(f.fileno())
        except OSError as exc:
            log_error = str(exc)
        result = subprocess.run(['/usr/bin/pbcopy'], input=link, text=True, capture_output=True)
        if log_error:
            notify('Invio riuscito, ma storico non aggiornato. Conserva il link mostrato.')
            dialog('Invio riuscito, ma non è stato possibile salvare lo storico:\n' + log_error + '\nLink:\n' + link)
        elif result.returncode:
            dialog('Invio riuscito e registrato, ma copia negli appunti non riuscita. Link:\n' + link)
        else:
            notify('Invio riuscito: link copiato e salvato nello storico. Disponibilità indicativa: 15 giorni, max 250 download.')

if __name__ == '__main__':
    try:
        main()
    except Exception as exc:
        notify('Invio non completato. Consulta il messaggio di errore.')
        try:
            dialog(str(exc))
        except Exception:
            pass
        print(str(exc), file=sys.stderr)
        sys.exit(1)
