// Anteprime tramite la shell di Windows (le stesse di Esplora file).
using System;
using System.Drawing;
using System.Drawing.Imaging;
using System.IO;
using System.Runtime.InteropServices;

public static class Miniature
{
    [StructLayout(LayoutKind.Sequential)]
    struct SIZE { public int cx, cy; }

    [ComImport, Guid("bcc18b79-ba16-442f-80c4-8a59c30c463b"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
    interface IShellItemImageFactory
    {
        [PreserveSig] int GetImage(SIZE size, int flags, out IntPtr bitmap);
    }

    [DllImport("shell32.dll")]
    static extern int SHGetIDListFromObject([MarshalAs(UnmanagedType.IUnknown)] object item, out IntPtr pidl);

    [DllImport("shell32.dll")]
    static extern int SHCreateItemFromIDList(IntPtr pidl, [In] ref Guid iid, out IShellItemImageFactory factory);

    [DllImport("gdi32.dll")]
    static extern bool DeleteObject(IntPtr handle);

    // Restituisce un JPEG, oppure null se Windows non ha un'anteprima.
    public static byte[] Jpeg(object shellItem, int side)
    {
        IntPtr pidl;
        if (SHGetIDListFromObject(shellItem, out pidl) != 0) return null;
        IShellItemImageFactory factory = null;
        IntPtr bitmap = IntPtr.Zero;
        try
        {
            Guid iid = typeof(IShellItemImageFactory).GUID;
            if (SHCreateItemFromIDList(pidl, ref iid, out factory) != 0) return null;
            SIZE size = new SIZE { cx = side, cy = side };
            const int BiggerSizeOk = 0x1, ThumbnailOnly = 0x8;
            if (factory.GetImage(size, BiggerSizeOk | ThumbnailOnly, out bitmap) != 0) return null;
            using (Bitmap image = Image.FromHbitmap(bitmap))
            using (MemoryStream stream = new MemoryStream())
            {
                image.Save(stream, ImageFormat.Jpeg);
                return stream.ToArray();
            }
        }
        finally
        {
            if (bitmap != IntPtr.Zero) DeleteObject(bitmap);
            if (factory != null) Marshal.ReleaseComObject(factory);
            Marshal.FreeCoTaskMem(pidl);
        }
    }
}
