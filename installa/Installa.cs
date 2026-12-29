// IPhoneClean-Installa.exe: scompatta il pacchetto che porta dentro, crea i collegamenti e apre l'app.
// Per l'utente corrente, senza diritti di amministratore. Non cancella e non sovrascrive nulla:
// sopra un'installazione esistente aggiunge versioni\X.Y.Z, come fa l'aggiornamento.
using System;
using System.Diagnostics;
using System.IO;
using System.IO.Compression;
using System.Reflection;
using System.Windows.Forms;

static class Installa
{
    const string Nome = "IPhoneClean";

    // Per le prove: /prova:CARTELLA installa li' senza domande, collegamenti e avvio.
    [STAThread]
    static int Main(string[] argomenti)
    {
        string prova = null;
        foreach (string a in argomenti)
            if (a.StartsWith("/prova:")) prova = a.Substring(7);
        string cartella = prova ?? Path.Combine(
            Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData), "Programs", Nome);
        string versione = Assembly.GetExecutingAssembly().GetName().Version.ToString(3);

        if (prova == null && MessageBox.Show(
                "Installare " + Nome + " " + versione + " in\n" + cartella + "?\n\n" +
                "L'app si aggiorna da sola a ogni avvio.",
                Nome, MessageBoxButtons.OKCancel, MessageBoxIcon.Question) != DialogResult.OK) return 0;
        try
        {
            Scompatta(cartella, versione);
            if (prova != null) return 0;
            // La finestra propria: in app\client, oppure nella versione appena aggiunta accanto.
            string finestra = Path.Combine(cartella, @"app\client\IPhoneClean.exe");
            if (!File.Exists(finestra)) finestra = Path.Combine(cartella, "versioni", versione, @"app\client\IPhoneClean.exe");
            Collega(Environment.SpecialFolder.Programs, finestra, cartella);
            Collega(Environment.SpecialFolder.DesktopDirectory, finestra, cartella);
            Process.Start(finestra);
            return 0;
        }
        catch (Exception e)
        {
            if (prova == null) MessageBox.Show("Installazione non riuscita: " + e.Message, Nome, MessageBoxButtons.OK, MessageBoxIcon.Error);
            else Console.Error.WriteLine(e.Message);
            return 1;
        }
    }

    static void Scompatta(string cartella, string versione)
    {
        bool nuova = !Directory.Exists(cartella) || Directory.GetFileSystemEntries(cartella).Length == 0;
        if (!nuova && !File.Exists(Path.Combine(cartella, "app", "aggiorna.ps1")))
            throw new IOException("La cartella " + cartella + " contiene altri file.");

        string finale = nuova ? cartella : Path.Combine(cartella, "versioni", versione);
        if (!nuova && (Directory.Exists(finale) || VersioneDi(cartella) == versione)) return;

        // Prima in una cartella provvisoria: un'installazione interrotta non lascia un'app a meta'.
        string provvisoria = finale + ".parziale-" + DateTime.Now.ToString("yyyyMMdd-HHmmss");
        Directory.CreateDirectory(Path.GetDirectoryName(provvisoria));
        using (Stream pacchetto = Assembly.GetExecutingAssembly().GetManifestResourceStream("IPhoneClean.zip"))
        using (ZipArchive zip = new ZipArchive(pacchetto, ZipArchiveMode.Read))
            zip.ExtractToDirectory(provvisoria);
        if (!Directory.Exists(finale)) { Directory.Move(provvisoria, finale); return; }
        // Cartella gia' presente ma vuota: si sposta il contenuto, senza rimuovere nulla.
        foreach (string voce in Directory.GetFileSystemEntries(provvisoria))
            Directory.Move(voce, Path.Combine(finale, Path.GetFileName(voce)));
    }

    static string VersioneDi(string cartella)
    {
        string file = Path.Combine(cartella, "app", "versione.txt");
        return File.Exists(file) ? File.ReadAllText(file).Trim() : "";
    }

    static void Collega(Environment.SpecialFolder dove, string programma, string cartella)
    {
        object shell = Activator.CreateInstance(Type.GetTypeFromProgID("WScript.Shell"));
        string file = Path.Combine(Environment.GetFolderPath(dove), Nome + ".lnk");
        object collegamento = shell.GetType().InvokeMember("CreateShortcut", BindingFlags.InvokeMethod, null, shell, new object[] { file });
        Imposta(collegamento, "TargetPath", programma);
        Imposta(collegamento, "Arguments", "");   // un collegamento precedente poteva averne
        Imposta(collegamento, "WorkingDirectory", cartella);
        Imposta(collegamento, "WindowStyle", 1);
        collegamento.GetType().InvokeMember("Save", BindingFlags.InvokeMethod, null, collegamento, null);
    }

    static void Imposta(object oggetto, string proprieta, object valore)
    {
        oggetto.GetType().InvokeMember(proprieta, BindingFlags.SetProperty, null, oggetto, new object[] { valore });
    }
}
