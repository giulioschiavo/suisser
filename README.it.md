# Suisser

**[English](README.md)**

**[Scarica Suisser 2.2.1 Universal per Apple Silicon e Intel](https://github.com/giulioschiavo/suisser/releases/download/v2.2.1/Suisser-2.2.1-macOS-universal.zip)** · [Release](https://github.com/giulioschiavo/suisser/releases)

Suisser è un’app macOS indipendente, ideata e mantenuta da Giulio Schiavo, per inviare e scaricare trasferimenti SwissTransfer con un’interfaccia nativa AppKit. Questa è la prima release pubblica. Non è un’app ufficiale Infomaniak e non è affiliata né approvata da Infomaniak o SwissTransfer.

SwissTransfer è un servizio di terze parti: sito, endpoint, limiti, autenticazione e disponibilità possono cambiare. Prima dell’uso consulta [DISCLAIMER.md](DISCLAIMER.md), [PRIVACY.md](PRIVACY.md) e [SECURITY.md](SECURITY.md).

## Funzioni

- Invio di un file, una cartella o più elementi del Finder come un unico ZIP.
- Link con i limiti indicati dal servizio: 15 giorni e massimo 250 download.
- Upload multipart con fino a tre parti trasferite in parallelo.
- Download dei link SwissTransfer `/d/` e `/dl/` supportati.
- Cartella di download configurabile, predefinita `~/Downloads/Suisser`, senza spostare i file esistenti né sovrascriverli.
- Storico locale CSV consultabile e ricercabile.
- Azioni Finder, menu-bar, finestra nativa di download e finestra About con versione e build.
- Email mittente configurabile dal menu **Suisser → Email mittente…**; al primo upload viene richiesta se non è stata impostata.
- Estensione Chrome facoltativa, caricata manualmente.

L’app non include il login a un account SwissTransfer. Il servizio può richiedere un codice email al mittente. Può inoltre richiedere una prova computazionale Altcha SHA-256, gestita automaticamente in locale da Suisser senza immagini o CAPTCHA visuali. Questi passaggi dipendono dal servizio e non compaiono necessariamente a ogni invio.

L’upload usa l’adattatore HTTPS incluso nel progetto e non è un wrapper della dipendenza Swissfer/`swisstransfer`. Lo storico viene aggiornato solo dopo la conferma di un link finale da parte del servizio remoto.

![Finestra di upload](docs/screenshots/upload.png)

![Finestra di download](docs/screenshots/download.png)

![Storico locale](docs/screenshots/history.png)

### Impostazioni e Informazioni

<img src="docs/screenshots/settings.png" width="580" alt="Impostazioni Suisser">

<img src="docs/screenshots/about.png" width="284" alt="Informazioni Suisser">

## Requisiti e release

- macOS 13 Ventura o successivo.
- Release precompilata Universal (`arm64` + `x86_64`) per macOS 13+.
- Python 3.9 o successivo, installato separatamente. Suisser verifica `/opt/homebrew/bin/python3`, `/usr/local/bin/python3` e `/usr/bin/python3`; non servono pacchetti pip.
- Connessione internet e, per l’invio, un’email mittente quando richiesta.

Upload e download sono stati provati su Apple Silicon. La slice Intel è stata compilata, firmata e ispezionata, ma non eseguita su un Mac Intel fisico.

La release è firmata ad hoc, non firmata Developer ID e non notarizzata, ed è distribuita fuori dal Mac App Store. macOS può mostrare un avviso al primo avvio. Scarica da una fonte attendibile e segui le [indicazioni ufficiali Apple](https://support.apple.com/102445); non disattivare Gatekeeper né rimuovere indiscriminatamente la quarantena.

## Installazione e uso

Scarica lo ZIP Universal, estrai `Suisser.app`, spostala in `/Applications` e aprila. Scegli o trascina file e cartelle, configura l’email mittente dal menu **Suisser → Email mittente…** e inserisci il codice SwissTransfer solo quando viene richiesto. Dopo un upload riuscito il link viene copiato negli appunti e salvato nello storico.

Incolla un link `/d/` o `/dl/` nella finestra di download. I link moderni protetti da password possono richiedere la password. I vecchi link protetti da password vanno aperti dal sito SwissTransfer.

## Impostazioni, aggiornamenti ed estensione Chrome

Dalle Impostazioni puoi scegliere la cartella di download. La modifica vale per i download futuri e non sposta i file già presenti.

Il controllo aggiornamenti è facoltativo e disattivato di default. Se attivato, verifica la release GitHub più recente all’avvio e poi al massimo ogni 24 ore mentre l’app è in esecuzione. Segnala nel menu la disponibilità di una release più nuova e non scarica né installa aggiornamenti automaticamente; quando attivo aggiunge una richiesta di rete a GitHub.

Dal menu Suisser scegli l’installazione dell’estensione Chrome e segui la guida in `chrome://extensions`: attiva **Modalità sviluppatore**, scegli **Carica estensione non pacchettizzata** e seleziona la cartella preparata dall’app. L’estensione accetta solo link HTTPS SwissTransfer `/d/` e `/dl/` e li apre in Suisser.

## Sviluppo

Con Apple Command Line Tools e Python 3.9+:

```sh
git clone https://github.com/giulioschiavo/suisser.git
cd suisser
python3 scripts/build.py --arch universal
python3 tests/test_upload.py
```

La build produce `build/Suisser.app` e usa la firma ad hoc. Per licenza, privacy, sicurezza e limiti d’uso consulta [LICENSE](LICENSE), [DISCLAIMER.md](DISCLAIMER.md), [PRIVACY.md](PRIVACY.md) e [SECURITY.md](SECURITY.md).
