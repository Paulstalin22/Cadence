using System;
using System.Windows.Media;
using System.Windows.Media.Imaging;

namespace Cadence;

/// <summary>Picks the most vivid colour in an album cover, adjusted so it stays readable as text.</summary>
public static class AlbumColor
{
    public static Color? Vivid(BitmapSource image)
    {
        try
        {
            const int size = 32;
            var scaled = new TransformedBitmap(image, new ScaleTransform((double)size / image.PixelWidth, (double)size / image.PixelHeight));
            var bgra = new FormatConvertedBitmap(scaled, PixelFormats.Bgra32, null, 0);
            int w = bgra.PixelWidth, h = bgra.PixelHeight;
            var px = new byte[w * h * 4];
            bgra.CopyPixels(px, w * 4, 0);

            // Group pixels into 12 hue buckets, weighting colourful bright pixels most.
            var score = new double[12]; var rs = new double[12]; var gs = new double[12]; var bs = new double[12];
            for (int i = 0; i < px.Length; i += 4)
            {
                double b = px[i] / 255.0, g = px[i + 1] / 255.0, r = px[i + 2] / 255.0;
                var (hue, sat, val) = ToHsv(r, g, b);
                if (sat <= 0.25 || val <= 0.3) continue;
                double weight = sat * sat * val;
                int k = (int)(hue * 12) % 12;
                score[k] += weight; rs[k] += r * weight; gs[k] += g * weight; bs[k] += b * weight;
            }
            int best = 0;
            for (int k = 1; k < 12; k++) if (score[k] > score[best]) best = k;
            if (score[best] <= w * h * 0.01) return null;   // a black-and-white cover
            var (h2, s2, v2) = ToHsv(rs[best] / score[best], gs[best] / score[best], bs[best] / score[best]);
            return FromHsv(h2, Math.Clamp(s2 * 1.15, 0.55, 0.85), Math.Max(v2, 0.95));
        }
        catch { return null; }
    }

    public static (double H, double S, double V) ToHsv(double r, double g, double b)
    {
        double max = Math.Max(r, Math.Max(g, b)), min = Math.Min(r, Math.Min(g, b)), d = max - min;
        double h = 0;
        if (d > 0)
        {
            if (max == r) h = ((g - b) / d) % 6;
            else if (max == g) h = (b - r) / d + 2;
            else h = (r - g) / d + 4;
            h /= 6;
            if (h < 0) h += 1;
        }
        return (h, max == 0 ? 0 : d / max, max);
    }

    public static Color FromHsv(double h, double s, double v)
    {
        double c = v * s, x = c * (1 - Math.Abs(h * 6 % 2 - 1)), m = v - c;
        (double r, double g, double b) = (int)(h * 6) switch
        {
            0 => (c, x, 0.0), 1 => (x, c, 0.0), 2 => (0.0, c, x),
            3 => (0.0, x, c), 4 => (x, 0.0, c), _ => (c, 0.0, x),
        };
        return Color.FromRgb((byte)Math.Round((r + m) * 255), (byte)Math.Round((g + m) * 255), (byte)Math.Round((b + m) * 255));
    }
}
