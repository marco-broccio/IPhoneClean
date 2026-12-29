// Eliminazione di un singolo elemento tramite la shell di Windows. E' definitiva.
// Va chiamata solo dopo una copia verificata (lo controlla server.ps1).
using System;
using System.Runtime.InteropServices;

public static class Eliminazione
{
    // Il tipo serve perche' Windows riceva il puntatore IShellItem e non un IUnknown generico.
    [ComImport, Guid("43826d1e-e718-42ee-bc55-a1e261c37bfe"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
    interface IShellItem { }

    [ComImport, Guid("947aab5f-0a5c-4c13-b4d6-4bf7836fc9f8"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
    interface IFileOperation
    {
        // L'ordine dei metodi deve seguire quello di Windows: quelli non usati sono segnaposto.
        void Advise();
        void Unadvise();
        void SetOperationFlags(uint flags);
        void SetProgressMessage();
        void SetProgressDialog();
        void SetProperties();
        void SetOwnerWindow();
        void ApplyPropertiesToItem();
        void ApplyPropertiesToItems();
        void RenameItem();
        void RenameItems();
        void MoveItem();
        void MoveItems();
        void CopyItem();
        void CopyItems();
        void DeleteItem(IShellItem item, IntPtr sink);
        void DeleteItems();
        void NewItem();
        [PreserveSig] int PerformOperations();
        void GetAnyOperationsAborted([MarshalAs(UnmanagedType.Bool)] out bool aborted);
    }

    [ComImport, Guid("3ad05575-8857-4850-9277-11b85bdb8e09")]
    class FileOperation { }

    [DllImport("shell32.dll")]
    static extern int SHGetIDListFromObject([MarshalAs(UnmanagedType.IUnknown)] object item, out IntPtr pidl);

    [DllImport("shell32.dll")]
    static extern int SHCreateItemFromIDList(IntPtr pidl, [In] ref Guid iid, out IShellItem item);

    // Restituisce false se Windows o il telefono rifiutano.
    public static bool Elimina(object shellItem)
    {
        IntPtr pidl;
        if (SHGetIDListFromObject(shellItem, out pidl) != 0) return false;
        try
        {
            IShellItem item;
            Guid iid = typeof(IShellItem).GUID;
            if (SHCreateItemFromIDList(pidl, ref iid, out item) != 0) return false;
            IFileOperation operazione = (IFileOperation)new FileOperation();
            try
            {
                const uint Silenzioso = 0x4, SenzaConferma = 0x10, SenzaErroriAVideo = 0x400;
                operazione.SetOperationFlags(Silenzioso | SenzaConferma | SenzaErroriAVideo);
                operazione.DeleteItem(item, IntPtr.Zero);
                if (operazione.PerformOperations() != 0) return false;
                bool interrotta;
                operazione.GetAnyOperationsAborted(out interrotta);
                return !interrotta;
            }
            finally
            {
                Marshal.ReleaseComObject(operazione);
                Marshal.ReleaseComObject(item);
            }
        }
        finally { Marshal.FreeCoTaskMem(pidl); }
    }
}
