// IPhoneClean.exe: la finestra propria dell'app.
// Senza argomenti avvia (nascosto) il programma che parla col telefono, il quale riapre questo
// eseguibile con l'indirizzo dell'interfaccia: la si mostra con WebView2, gia' presente in Windows.
using System;
using System.Diagnostics;
using System.Drawing;
using System.IO;
using System.Net;
using System.Runtime.CompilerServices;
using System.Runtime.InteropServices;
using System.Windows.Forms;
using Microsoft.Web.WebView2.Core;
using Microsoft.Web.WebView2.WinForms;

static class Programma
{
    [DllImport("user32.dll")]
    static extern bool SetProcessDPIAware();

    [STAThread]
    static void Main(string[] argomenti)
    {
        if (argomenti.Length == 0) { Avvia(); return; }
        Uri indirizzo;
        if (!Uri.TryCreate(argomenti[0], UriKind.Absolute, out indirizzo) || !indirizzo.IsLoopback) return;  // solo l'app locale
        SetProcessDPIAware();
        Application.EnableVisualStyles();
        try { Mostra(indirizzo); }
        catch (Exception) { ApriInEdge(indirizzo); }   // librerie o componente mancanti
    }

    // L'eseguibile sta in app\client; in un aggiornamento, in versioni\X.Y.Z\app\client: si riparte dalla radice.
    static void Avvia()
    {
        DirectoryInfo radice = new DirectoryInfo(AppDomain.CurrentDomain.BaseDirectory.TrimEnd('\\')).Parent.Parent;
        if (radice.Parent != null && radice.Parent.Name == "versioni") radice = radice.Parent.Parent;
        string script = Path.Combine(radice.FullName, "app", "aggiorna.ps1");
        ProcessStartInfo avvio = new ProcessStartInfo(
            Path.Combine(Environment.SystemDirectory, @"WindowsPowerShell\v1.0\powershell.exe"),
            "-NoProfile -ExecutionPolicy Bypass -File \"" + script + "\"");
        avvio.UseShellExecute = false;
        avvio.CreateNoWindow = true;
        Process.Start(avvio);
    }

    public static void ApriInEdge(Uri indirizzo)
    {
        try { Process.Start("msedge", "\"--app=" + indirizzo.AbsoluteUri + "\""); }
        catch (Exception) { Process.Start(indirizzo.AbsoluteUri); }
    }

    [MethodImpl(MethodImplOptions.NoInlining)]
    static void Mostra(Uri indirizzo) { Application.Run(new Finestra(indirizzo)); }
}

sealed class Finestra : Form
{
    readonly Uri indirizzo;
    readonly WebView2 vista = new WebView2();
    readonly Timer battito = new Timer();
    bool ripiego;

    public Finestra(Uri dove)
    {
        indirizzo = dove;
        Text = "IPhoneClean";
        Icon = Icon.ExtractAssociatedIcon(Application.ExecutablePath);
        Rectangle schermo = Screen.PrimaryScreen.WorkingArea;
        Size = new Size(Math.Min(1500, schermo.Width * 9 / 10), Math.Min(1000, schermo.Height * 9 / 10));
        StartPosition = FormStartPosition.CenterScreen;
        vista.Dock = DockStyle.Fill;
        Controls.Add(vista);
        // Finche' la finestra e' aperta il programma nascosto non si spegne per inattivita'.
        battito.Interval = 60000;
        battito.Tick += delegate { Chiama("GET", "api/ping"); };
        battito.Start();
        Load += Carica;
        FormClosed += delegate { if (!ripiego) Chiama("POST", "api/esci"); };
    }

    async void Carica(object mittente, EventArgs e)
    {
        try
        {
            string dati = Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData), @"IPhoneClean\WebView2");
            CoreWebView2Environment ambiente = await CoreWebView2Environment.CreateAsync(null, dati, null);
            await vista.EnsureCoreWebView2Async(ambiente);
            vista.CoreWebView2.Settings.AreDevToolsEnabled = false;
            vista.CoreWebView2.Settings.IsStatusBarEnabled = false;
            vista.CoreWebView2.Navigate(indirizzo.AbsoluteUri);
        }
        catch (Exception)
        {
            ripiego = true;
            Programma.ApriInEdge(indirizzo);
            Close();
        }
    }

    // La chiave e' la parte dopo # dell'indirizzo.
    void Chiama(string metodo, string percorso)
    {
        try
        {
            HttpWebRequest richiesta = (HttpWebRequest)WebRequest.Create(new Uri(indirizzo, "/" + percorso));
            richiesta.Method = metodo;
            richiesta.Proxy = null;
            richiesta.Timeout = 2000;
            richiesta.Headers["X-Chiave"] = indirizzo.Fragment.TrimStart('#').Split('&')[0];
            if (metodo == "POST") richiesta.ContentLength = 0;
            // Il battito non deve bloccare la finestra; alla chiusura invece si aspetta l'invio.
            if (metodo == "GET") richiesta.BeginGetResponse(r => { try { richiesta.EndGetResponse(r).Close(); } catch (WebException) { } }, null);
            else richiesta.GetResponse().Close();
        }
        catch (WebException) { }
    }
}
