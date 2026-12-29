# IPhoneClean

Vedi cosa occupa spazio sul tuo iPhone e copia foto e video sul computer o su un disco esterno. Per Windows, senza installare nulla.

**IPhoneClean non cancella nessun file**, né sul telefono né sul computer.

## Avvio
1. Collega l'iPhone, sbloccalo e tocca **Consenti**.
2. Fai doppio clic su `IPhoneClean.cmd`.

Si apre una finestra con:

- **Spazio:** memoria libera e quanto occupano video, foto, Live Photo e screenshot.
- **Galleria:** anteprime per mese o per peso, filtri, "non ancora copiati". Doppio clic per ingrandire.
- **Duplicati:** file con la stessa dimensione, con confronto del contenuto per confermarli.
- **Libera spazio:** cosa conviene togliere, con un elenco da salvare. La cancellazione la fai tu dal telefono.
- **Trasferimenti:** storico delle copie.

La copia va in `AAAA\MM`, viene riletta dal telefono per verificarla, non sovrascrive e conserva la data. Se si interrompe resta un file `.parziale`, che il tentativo successivo riscrive. Storico ed elenchi stanno in `%USERPROFILE%\iPhoneClean-dati`.

## Cosa manca
- Cancellazione e spostamento (rimandati di proposito).
- Spazio occupato dalle singole app: richiede il componente USB di Apple. C'è solo un prototipo in `prototipo/spazio-app`, mai provato su un telefono.
- Conversione HEIC in JPEG, foto simili, compressione video.
- Installer, macOS, Linux e Android.

## Cartelle
| Cartella | Contenuto |
|---|---|
| `app/` | l'applicazione |
| `prototipo/` | analisi e copia da riga di comando (`iphone.ps1 info\|media\|copy`) |

`prototipo/spazio-app` usa `pymobiledevice3` (GPL-3.0): solo per le prove.
