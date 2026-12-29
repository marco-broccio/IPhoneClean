// Lettura in streaming dei file (telefono o disco) con impronta SHA-256.
// Non cancella mai nulla: una copia non riuscita resta come ".parziale".
using System;
using System.Collections.Generic;
using System.IO;
using System.Runtime.InteropServices;
using System.Runtime.InteropServices.ComTypes;
using System.Security.Cryptography;

public sealed class Lettore : IDisposable
{
    [ComImport, Guid("43826d1e-e718-42ee-bc55-a1e261c37bfe"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
    interface IShellItem
    {
        [PreserveSig] int BindToHandler(IntPtr context, [In] ref Guid handler, [In] ref Guid iid, out IStream stream);
    }

    [DllImport("shell32.dll")]
    static extern int SHGetIDListFromObject([MarshalAs(UnmanagedType.IUnknown)] object item, out IntPtr pidl);

    [DllImport("shell32.dll")]
    static extern int SHCreateItemFromIDList(IntPtr pidl, [In] ref Guid iid, out IShellItem item);

    IStream stream;
    readonly SHA256 sha = SHA256.Create();
    readonly byte[] buffer = new byte[1 << 20];
    readonly IntPtr letti = Marshal.AllocCoTaskMem(4);
    public long Fatti { get; private set; }

    public Lettore(object shellItem)
    {
        IntPtr pidl;
        Marshal.ThrowExceptionForHR(SHGetIDListFromObject(shellItem, out pidl));
        try
        {
            IShellItem item;
            Guid iid = typeof(IShellItem).GUID;
            Marshal.ThrowExceptionForHR(SHCreateItemFromIDList(pidl, ref iid, out item));
            Guid handler = new Guid("1cebb3ab-7c10-499a-a417-92ca16c4cb83"); // BHID_Stream
            Guid iidStream = typeof(IStream).GUID;
            Marshal.ThrowExceptionForHR(item.BindToHandler(IntPtr.Zero, ref handler, ref iidStream, out stream));
        }
        finally { Marshal.FreeCoTaskMem(pidl); }
    }

    // Legge al massimo "quanti" byte; restituisce true quando il file e' finito.
    public bool Avanza(long quanti, Stream uscita)
    {
        long obiettivo = Fatti + quanti;
        while (Fatti < obiettivo)
        {
            stream.Read(buffer, buffer.Length, letti);
            int n = Marshal.ReadInt32(letti);
            if (n <= 0) return true;
            sha.TransformBlock(buffer, 0, n, null, 0);
            if (uscita != null) uscita.Write(buffer, 0, n);
            Fatti += n;
        }
        return false;
    }

    public string Impronta()
    {
        sha.TransformFinalBlock(buffer, 0, 0);
        return BitConverter.ToString(sha.Hash).Replace("-", "");
    }

    public void Dispose()
    {
        if (stream != null) { Marshal.ReleaseComObject(stream); stream = null; }
        Marshal.FreeCoTaskMem(letti);
        sha.Dispose();
    }
}

// Copia a passi: cosi' l'interfaccia mostra l'avanzamento e puo' fermarsi.
public sealed class Copia : IDisposable
{
    readonly object voce;
    readonly long byteAttesi;
    readonly DateTime data;
    readonly string cartella, nome, parziale;
    Lettore lettore;
    FileStream uscita;
    string impronta;
    readonly List<string> esistenti = new List<string>();

    public string Fase { get; private set; }     // confronto, copia, verifica, fatto
    public string Finale { get; private set; }
    public string Impronta { get { return impronta; } }
    public bool GiaPresente { get; private set; }
    public long Fatti { get { return lettore == null ? byteAttesi : lettore.Fatti; } }

    public Copia(object shellItem, string nomeFile, long dimensione, DateTime dataFile, string destinazione)
    {
        voce = shellItem; byteAttesi = dimensione; data = dataFile; nome = Path.GetFileName(nomeFile);
        cartella = Path.Combine(destinazione, data.ToString("yyyy"), data.ToString("MM"));
        Directory.CreateDirectory(cartella);
        long liberi = new DriveInfo(Path.GetPathRoot(Path.GetFullPath(cartella))).AvailableFreeSpace;
        if (liberi < byteAttesi) throw new IOException("Spazio insufficiente sul disco di destinazione.");
        parziale = Path.Combine(cartella, nome + ".parziale");

        foreach (string candidato in Varianti(Path.Combine(cartella, nome)))
            if (new FileInfo(candidato).Length == byteAttesi) esistenti.Add(candidato);
        lettore = new Lettore(voce);
        if (esistenti.Count > 0) Fase = "confronto";
        else ApriUscita();
    }

    void ApriUscita()
    {
        uscita = new FileStream(parziale, FileMode.Create, FileAccess.Write);
        Fase = "copia";
    }

    public void Avanza(long quanti)
    {
        if (Fase == "fatto" || !lettore.Avanza(quanti, uscita)) return;
        if (lettore.Fatti != byteAttesi)
            throw new IOException("Lettura interrotta: controlla il cavo e che il telefono sia sbloccato.");
        string letta = lettore.Impronta();
        lettore.Dispose();
        lettore = null;

        if (Fase == "confronto")
        {
            foreach (string candidato in esistenti)
                if (ImprontaFile(candidato) == letta) { Finale = candidato; impronta = letta; GiaPresente = true; Fase = "fatto"; return; }
            lettore = new Lettore(voce);
            ApriUscita();
        }
        else if (Fase == "copia")
        {
            uscita.Dispose();
            uscita = null;
            impronta = letta;
            lettore = new Lettore(voce);
            Fase = "verifica";
        }
        else
        {
            if (letta != impronta || ImprontaFile(parziale) != impronta)
                throw new IOException("Verifica fallita: la copia non coincide con l'originale (resta il file .parziale).");
            Finale = NomeLibero(Path.Combine(cartella, nome));
            File.Move(parziale, Finale);
            File.SetLastWriteTime(Finale, data);
            Fase = "fatto";
        }
    }

    static string ImprontaFile(string percorso)
    {
        using (SHA256 s = SHA256.Create())
        using (FileStream f = File.OpenRead(percorso))
            return BitConverter.ToString(s.ComputeHash(f)).Replace("-", "");
    }

    static string Numerato(string percorso, int n)
    {
        return Path.Combine(Path.GetDirectoryName(percorso),
            Path.GetFileNameWithoutExtension(percorso) + " (" + n + ")" + Path.GetExtension(percorso));
    }

    // Il file con quel nome e le sue copie numerate: "nome", "nome (2)", ...
    public static List<string> Varianti(string percorso)
    {
        List<string> trovati = new List<string>();
        string prova = percorso;
        for (int n = 2; File.Exists(prova); n++) { trovati.Add(prova); prova = Numerato(percorso, n); }
        return trovati;
    }

    static string NomeLibero(string percorso)
    {
        string prova = percorso;
        for (int n = 2; File.Exists(prova); n++) prova = Numerato(percorso, n);
        return prova;
    }

    public void Dispose()
    {
        if (uscita != null) { uscita.Dispose(); uscita = null; }
        if (lettore != null) { lettore.Dispose(); lettore = null; }
    }
}
