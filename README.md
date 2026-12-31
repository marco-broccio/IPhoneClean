# IPhoneClean

Vedi cosa occupa spazio sul tuo iPhone e copia foto e video sul computer o su un disco esterno. Per Windows, senza installare nulla.

Dal telefono elimina **solo quando lo chiedi e confermi**, e solo file di cui ha appena verificato la copia. Sul computer non cancella nulla.

## Avvio
1. Collega l'iPhone, sbloccalo e tocca **Consenti**.
2. Apri **IPhoneClean** dal desktop o dal menu Start.

Per installarla scarica `IPhoneClean-Installa.exe` dalla [pagina dei rilasci](https://github.com/marco-broccio/IPhoneClean/releases/latest). L'eseguibile non è firmato: se Windows mostra "PC protetto", scegli **Ulteriori informazioni** e poi **Esegui comunque**. Si installa in `%LOCALAPPDATA%\Programs\IPhoneClean`; per toglierla elimina quella cartella e i due collegamenti. In alternativa estrai `IPhoneClean.zip` e avvia `IPhoneClean.cmd`.

Si apre la finestra dell'app (da una copia del codice serve prima `.\client\crea.ps1`, altrimenti si apre in Edge) con:

- **Spazio:** memoria libera e quanto occupano video, foto, Live Photo e screenshot.
- **Galleria:** anteprime per mese o per peso, filtri, "non ancora copiati", selezione di una riga intera. Doppio clic per ingrandire.
- **Duplicati:** file con la stessa dimensione, con confronto del contenuto per confermarli.
- **Libera spazio:** cosa conviene togliere. La cancellazione la fai tu dal telefono.
- **Trasferimenti:** storico delle copie.

Se tra i mesi letti ne manca qualcuno l'app lo segnala e dice se li hai eliminati con l'app. Altrimenti può dipendere da iCloud: con "Ottimizza spazio iPhone" gli originali stanno su iCloud e via cavo non si vedono.

Con dei file selezionati scegli **Copia su PC** (sul telefono resta tutto), **Copia su PC ed elimina** oppure **Elimina** (senza salvare nulla). Anche la copia comprende i file collegati. L'eliminazione è definitiva e porta con sé i file collegati (versione modificata, video della Live Photo). Con Foto di iCloud attivo il telefono di solito la rifiuta.

La copia va in `AAAA\MM`, viene riletta dal telefono per verificarla, non sovrascrive e conserva la data. Se si interrompe resta un file `.parziale`, che il tentativo successivo riscrive. Lo storico sta in `%USERPROFILE%\iPhoneClean-dati`.

## Cosa manca
- La prova dell'eliminazione su un iPhone vero: finora è stata provata solo su file di prova.
- Spazio occupato dalle singole app: richiede il componente USB di Apple. C'è solo un prototipo in `prototipo/spazio-app`, mai provato su un telefono.
- Conversione HEIC in JPEG, foto simili, compressione video.
- Firma dell'installatore, macOS, Linux e Android.

## Cartelle
| Cartella | Contenuto |
|---|---|
| `app/` | l'applicazione |
| `client/` | la finestra propria dell'app (WebView2) |
| `installa/` | l'installatore |
| `prototipo/` | analisi e copia da riga di comando (`iphone.ps1 info\|media\|copy`) |

`prototipo/spazio-app` usa `pymobiledevice3` (GPL-3.0): solo per le prove.

## Versioni e aggiornamenti

All'avvio l'app controlla l'ultimo rilascio su GitHub e, se è più nuovo, lo scarica in `versioni\X.Y.Z` e apre quello. Non sovrascrive e non cancella la versione precedente. Senza rete parte quella installata. Chi la usa la installa una volta sola. In una copia clonata con git l'aggiornamento è spento.

Per pubblicare una versione (GitHub Actions esegue le prove e crea il rilascio):

```powershell
git tag v1.0.1
```

```powershell
git push origin v1.0.1
```
