using System;
using System.Drawing;
using System.Drawing.Drawing2D;
using System.Drawing.Imaging;
using System.IO;
using System.Runtime.InteropServices;

public static class PictureThumbnail {
    [StructLayout(LayoutKind.Sequential)]
    struct Rect { public int Left, Top, Right, Bottom; }
    [DllImport("user32.dll")] static extern IntPtr SetThreadDpiAwarenessContext(IntPtr context);
    [DllImport("user32.dll")] static extern bool GetWindowRect(IntPtr window, out Rect rect);
    [DllImport("user32.dll")] static extern bool PrintWindow(IntPtr window, IntPtr dc, uint flags);

    // UIA uses physical screen pixels. Render just the QQ window, even when parked.
    public static string Capture(IntPtr window, int left, int top, int width, int height) {
        IntPtr old = SetThreadDpiAwarenessContext(new IntPtr(-4));
        if (old == IntPtr.Zero) return null;
        try {
            Rect bounds;
            if (!GetWindowRect(window, out bounds)) return null;
            int w = bounds.Right - bounds.Left, h = bounds.Bottom - bounds.Top;
            var crop = new Rectangle(left - bounds.Left, top - bounds.Top, width, height);
            if (w <= 0 || h <= 0 || (long)w * h > 16777216 ||
                !new Rectangle(0, 0, w, h).Contains(crop)) return null;
            using (var frame = new Bitmap(w, h, PixelFormat.Format32bppRgb)) {
                using (var g = Graphics.FromImage(frame)) {
                    IntPtr dc = g.GetHdc();
                    try {
                        if (!PrintWindow(window, dc, 2)) return null; // PW_RENDERFULLCONTENT
                    } finally { g.ReleaseHdc(dc); }
                }
                Rect after;
                if (!GetWindowRect(window, out after) || !bounds.Equals(after)) return null;
                return Encode(frame, crop);
            }
        } finally { SetThreadDpiAwarenessContext(old); }
    }

    static string Encode(Bitmap frame, Rectangle crop) {
        if (crop.Width < 4 || crop.Height < 4 ||
            !new Rectangle(0, 0, frame.Width, frame.Height).Contains(crop)) return null;
        double scale = Math.Min(1.0, 320.0 / Math.Max(crop.Width, crop.Height));
        int w = Math.Max(1, (int)Math.Round(crop.Width * scale));
        int h = Math.Max(1, (int)Math.Round(crop.Height * scale));
        // Keep interpolation inside the picture. Adjacent chat pixels must stay private.
        using (var picture = frame.Clone(crop, PixelFormat.Format32bppRgb))
        using (var small = new Bitmap(w, h))
        using (var stream = new MemoryStream()) {
            using (var g = Graphics.FromImage(small))
            using (var attrs = new ImageAttributes()) {
                attrs.SetWrapMode(WrapMode.TileFlipXY);
                g.InterpolationMode = InterpolationMode.HighQualityBicubic;
                g.DrawImage(picture, new Rectangle(0, 0, w, h), 0, 0, crop.Width, crop.Height,
                            GraphicsUnit.Pixel, attrs);
            }
            // Some graphics drivers report success while returning a blank surface.
            Color first = small.GetPixel(0, 0);
            for (int y = 0; y < h; y += Math.Max(1, h / 24))
                for (int x = 0; x < w; x += Math.Max(1, w / 24))
                    if (small.GetPixel(x, y) != first) {
                        small.Save(stream, ImageFormat.Jpeg);
                        return Convert.ToBase64String(stream.ToArray());
                    }
            return null;
        }
    }
}
