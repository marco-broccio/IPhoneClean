# IPhoneClean

Tool per vedere cosa occupa spazio su un iPhone, copiare foto e video sul computer o su un disco esterno e liberare memoria. Prima iPhone, Android in seguito.

**Principio:** per foto e video l'utente non deve installare nulla.

## Stato
Prototipi per verificare la fattibilità. Nessuna interfaccia grafica.

| Cartella | Cosa fa | Richiede |
|---|---|---|
| `prototipo/` | foto e video: analisi, copia verificata (Windows) | nulla |
| `prototipo/spazio-app/` | spazio occupato dalle app (facoltativo, non ancora provato su telefono) | Python e il componente USB di Apple |

## Uso
Collega l'iPhone, sbloccalo, tocca **Consenti**. Poi, da PowerShell:

```powershell
powershell -ExecutionPolicy Bypass -File prototipo\iphone.ps1 info
```

Al posto di `info`: `media` (analisi) o `copy` (copia il file più grande). I risultati finiscono in `%USERPROFILE%\iPhoneProto`.

## Prossimi passi
1. Provare la cancellazione su una foto scattata apposta, con Foto di iCloud attivo e non.
2. App desktop (Tauri) con Home, Galleria, Duplicati e Trasferimenti.

`prototipo/spazio-app` usa `pymobiledevice3` (GPL-3.0): solo per le prove.
