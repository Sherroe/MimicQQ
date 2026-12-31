// Render the six loops of the chat logo as a multi-resolution Windows icon.
using System;
using System.Drawing;
using System.Drawing.Drawing2D;
using System.Drawing.Imaging;
using System.IO;

static class BuildIcon {
    static byte[] Render(int size) {
        using (var bitmap = new Bitmap(size,size))
        using (var g = Graphics.FromImage(bitmap))
        using (var fill = new LinearGradientBrush(new Rectangle(0,0,100,100),
            Color.FromArgb(30,183,150),Color.FromArgb(7,98,100),65f))
        using (var box = new GraphicsPath())
        using (var stroke = new Pen(Color.White, size<32 ? 6.4f : 5.6f))
        using (var stream = new MemoryStream()) {
            g.SmoothingMode = SmoothingMode.AntiAlias;
            g.ScaleTransform(size/100f,size/100f);
            box.AddArc(2,2,46,46,180,90);
            box.AddArc(52,2,46,46,270,90);
            box.AddArc(52,52,46,46,0,90);
            box.AddArc(2,52,46,46,90,90);
            box.CloseFigure();
            g.FillPath(fill,box);
            g.TranslateTransform(50,50);
            stroke.StartCap=stroke.EndCap=LineCap.Round;
            for(int i=0;i<6;i++) {
                g.DrawBezier(stroke,0,-12,0,-45,26,-36,26,-15);
                g.DrawLine(stroke,26,-15,10,-6);
                g.RotateTransform(60);
            }
            bitmap.Save(stream, ImageFormat.Png);
            return stream.ToArray();
        }
    }
    public static void Main(string[] args) {
        int[] sizes={16,24,32,48,64,128,256};
        byte[][] frames=Array.ConvertAll(sizes,Render);
        using(var writer=new BinaryWriter(File.Create(args[0]))) {
            writer.Write((ushort)0);writer.Write((ushort)1);writer.Write((ushort)sizes.Length);
            int offset=6+16*sizes.Length;
            for (int i=0;i<sizes.Length;i++) {
                writer.Write((byte)sizes[i]);writer.Write((byte)sizes[i]);writer.Write((ushort)0);
                writer.Write((ushort)1);writer.Write((ushort)32);
                writer.Write(frames[i].Length);writer.Write(offset);
                offset+=frames[i].Length;
            }
            foreach(var png in frames) writer.Write(png);
        }
    }
}
