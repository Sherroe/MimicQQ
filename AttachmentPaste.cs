// Windows PowerShell helper for one foreground paste. Never log clipboard data.
using System;
using System.Collections.Generic;
using System.Drawing;
using System.Drawing.Imaging;
using System.IO;
using System.Runtime.InteropServices;
using System.Text;
using System.Threading;
using System.Windows.Forms;

public sealed class AttachmentPaste : IDisposable {
    const uint BitmapFormat = 2, Dib = 8, FileDrop = 15, DibV5 = 17;
    [DllImport("user32.dll")] static extern bool OpenClipboard(IntPtr hwnd);
    [DllImport("user32.dll")] static extern bool CloseClipboard();
    [DllImport("user32.dll")] static extern bool EmptyClipboard();
    [DllImport("user32.dll", SetLastError=true)] static extern uint EnumClipboardFormats(uint last);
    [DllImport("user32.dll")] static extern IntPtr GetClipboardData(uint format);
    [DllImport("user32.dll")] static extern IntPtr SetClipboardData(uint format, IntPtr data);
    [DllImport("user32.dll")] static extern uint GetClipboardSequenceNumber();
    [DllImport("user32.dll")] static extern IntPtr GetClipboardOwner();
    [DllImport("user32.dll", CharSet=CharSet.Unicode)] static extern uint RegisterClipboardFormat(string name);
    [DllImport("kernel32.dll")] static extern IntPtr GlobalAlloc(uint flags, UIntPtr count);
    [DllImport("kernel32.dll")] static extern UIntPtr GlobalSize(IntPtr data);
    [DllImport("kernel32.dll")] static extern IntPtr GlobalLock(IntPtr data);
    [DllImport("kernel32.dll")] static extern bool GlobalUnlock(IntPtr data);
    [DllImport("kernel32.dll")] static extern IntPtr GlobalFree(IntPtr data);
    [DllImport("user32.dll")] static extern IntPtr GetForegroundWindow();
    [DllImport("user32.dll")] static extern short GetAsyncKeyState(int key);
    [DllImport("user32.dll")] static extern uint SendInput(uint count, Input[] inputs, int size);

    [StructLayout(LayoutKind.Sequential)]
    struct Input {
        public uint type;
        public KeyOrMouse data;
        public Input(ushort key, bool up) {
            type = 1;
            data = new KeyOrMouse { key=key, flags=up ? 2u : 0u };
        }
    }
    [StructLayout(LayoutKind.Explicit)]
    struct KeyOrMouse {
        [FieldOffset(0)] public ushort key;
        [FieldOffset(4)] public uint flags;
        [FieldOffset(0)] public MouseInput mouse; // INPUT union size and alignment on x86 and x64
    }
    [StructLayout(LayoutKind.Sequential)]
    struct MouseInput { public int x,y; public uint buttons,flags,time; public IntPtr extra; }

    readonly NativeWindow owner = new NativeWindow();
    readonly List<KeyValuePair<uint,byte[]>> saved = new List<KeyValuePair<uint,byte[]>>();
    uint sequence;
    bool active;
    public bool Unchanged {
        get { return active && sequence == GetClipboardSequenceNumber() && GetClipboardOwner() == owner.Handle; }
    }

    static byte[] FileList(string path) {
        // DROPFILES followed by a double-NUL-terminated UTF-16 path.
        byte[] name = Encoding.Unicode.GetBytes(path + "\0\0");
        byte[] result = new byte[20 + name.Length];
        result[0] = 20;
        result[16] = 1;
        Buffer.BlockCopy(name, 0, result, 20, name.Length);
        return result;
    }

    static byte[] ImageDib(string path) {
        using (var source = Image.FromFile(path)) {
            if ((long)source.Width * source.Height > 32000000) throw new InvalidDataException();
            using (var bitmap = new Bitmap(source.Width, source.Height, PixelFormat.Format24bppRgb))
            using (var graphics = Graphics.FromImage(bitmap))
            using (var buffer = new MemoryStream()) {
                graphics.Clear(Color.White);
                graphics.DrawImageUnscaled(source, 0, 0);
                bitmap.Save(buffer, ImageFormat.Bmp);
                // CF_DIB omits the 14-byte BITMAPFILEHEADER.
                var dib = new byte[buffer.Length - 14];
                Buffer.BlockCopy(buffer.GetBuffer(), 14, dib, 0, dib.Length);
                return dib;
            }
        }
    }

    void Open() {
        for (int i=0; i<20; i++) {
            if (OpenClipboard(owner.Handle)) return;
            Thread.Sleep(15);
        }
        throw new IOException("Clipboard busy");
    }

    // Snapshot while holding the clipboard. Abort before EmptyClipboard on an
    // unsupported handle, delayed format that cannot render, or oversized backup.
    void Save() {
        ulong available = 256UL * 1024 * 1024;
        bool bitmap = false, dib = false;
        uint format = 0;
        while ((format = EnumClipboardFormats(format)) != 0) {
            // Windows can regenerate CF_BITMAP, but only after a DIB was actually saved.
            if (format == BitmapFormat) { bitmap = true; continue; }
            if (format == 3 || format == 9 || format == 14 ||
                (format >= 0x80 && format < 0x400)) throw new InvalidDataException();
            IntPtr data = GetClipboardData(format);
            ulong size = GlobalSize(data).ToUInt64();
            if (data == IntPtr.Zero || size == 0 || size > available) throw new InvalidDataException();
            available -= size;
            var copy = new byte[size];
            IntPtr pointer = GlobalLock(data);
            if (pointer == IntPtr.Zero) throw new IOException();
            try { Marshal.Copy(pointer, copy, 0, copy.Length); }
            finally { GlobalUnlock(data); }
            saved.Add(new KeyValuePair<uint,byte[]>(format,copy));
            if (format == Dib || format == DibV5) dib = true;
        }
        if (Marshal.GetLastWin32Error() != 0 || (bitmap && !dib)) throw new IOException();
    }

    static void Put(uint format, byte[] bytes) {
        IntPtr handle = GlobalAlloc(2, (UIntPtr)bytes.Length);
        if (handle == IntPtr.Zero) throw new OutOfMemoryException();
        try {
            IntPtr pointer = GlobalLock(handle);
            if (pointer == IntPtr.Zero) throw new IOException();
            try { Marshal.Copy(bytes, 0, pointer, bytes.Length); }
            finally { GlobalUnlock(handle); }
            if (format == 0 || SetClipboardData(format, handle) == IntPtr.Zero) throw new IOException();
            handle = IntPtr.Zero; // ownership transferred to Windows
        } finally { if (handle != IntPtr.Zero) GlobalFree(handle); }
    }

    void Restore() {
        if (!EmptyClipboard()) throw new IOException();
        bool failed = false;
        foreach (var pair in saved) {
            try { Put(pair.Key, pair.Value); }
            catch (IOException) { failed = true; }
        }
        if (failed) throw new IOException("Clipboard restore incomplete");
    }

    public AttachmentPaste(string path, bool image) {
        owner.CreateHandle(new CreateParams { Parent = new IntPtr(-3) }); // HWND_MESSAGE
        try { Load(path, image); }
        catch { owner.DestroyHandle(); throw; }
    }

    public void NextImage(string path) {
        if (!active) throw new ObjectDisposedException("AttachmentPaste");
        Load(path, true);
    }

    void Load(string path, bool image) {
        string ext = Path.GetExtension(path).ToLowerInvariant();
        // Preserve animated GIF and WebP bytes using the original file representation.
        bool pixels = image && ext != ".gif" && ext != ".webp";
        byte[] payload = pixels ? ImageDib(path) : FileList(path);
        byte[] png = pixels && ext == ".png" ? File.ReadAllBytes(path) : null;
        Open();
        try {
            // Snapshot only once, then replace only our own preceding image.
            if (!active) Save();
            else if (!Unchanged) throw new IOException("Clipboard changed");
            if (!EmptyClipboard()) throw new IOException();
            try {
                Put(RegisterClipboardFormat("ExcludeClipboardContentFromMonitorProcessing"), new byte[4]);
                if (png != null) Put(RegisterClipboardFormat("PNG"), png);
                Put(pixels ? Dib : FileDrop, payload);
            } catch { Restore(); throw; }
        } finally { CloseClipboard(); }
        // CloseClipboard can publish additional formats and advance the sequence.
        // Unchanged also verifies ownership after taking this snapshot.
        sequence = GetClipboardSequenceNumber();
        active = true;
    }

    public string Paste(IntPtr target) {
        foreach (int key in new int[]{0x10,0x11,0x12,0x5B,0x5C,0x56})
            if (GetAsyncKeyState(key) < 0) return "keys";
        Input[] keys = { new Input(0x11,false), new Input(0x56,false),
                         new Input(0x56,true), new Input(0x11,true) };
        if (!Unchanged) return "clipboard";
        if (GetForegroundWindow() != target) return "foreground";
        int size = Marshal.SizeOf(typeof(Input));
        uint sent = SendInput(4,keys,size);
        if (sent != 0 && sent != 4) {
            // Release only keys that went down without a corresponding up.
            if (sent == 2) SendInput(1,new Input[]{keys[2]},size);
            SendInput(1,new Input[]{keys[3]},size);
            throw new IOException("Incomplete paste");
        }
        return sent == 4 ? "sent" : "blocked";
    }

    public void Dispose() {
        if (!active) return;
        try {
            Open();
            try { if (Unchanged) Restore(); }
            finally { CloseClipboard(); }
        } finally {
            active = false;
            saved.Clear();
            owner.DestroyHandle();
        }
    }
}
