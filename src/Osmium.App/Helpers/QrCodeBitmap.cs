using System.Runtime.InteropServices.WindowsRuntime;
using Microsoft.UI.Xaml.Media.Imaging;
using Osmium.Core.Helpers;

namespace Osmium.App.Helpers;

internal static class QrCodeBitmap
{
    public static WriteableBitmap Create(string content, int targetPixels)
    {
        bool[,] matrix = QrCodeEncoder.Encode(content);
        int modules = matrix.GetLength(0);
        const int quietZone = 4;
        int totalModules = modules + quietZone * 2;
        int scale = Math.Max(2, targetPixels / totalModules);
        int width = totalModules * scale;
        int height = width;

        byte[] bgra = new byte[width * height * 4];

        Array.Fill(bgra, (byte)255);

        for (int my = 0; my < modules; my++)
        {
            for (int mx = 0; mx < modules; mx++)
            {
                if (!matrix[my, mx]) continue;
                int py0 = (my + quietZone) * scale;
                int px0 = (mx + quietZone) * scale;
                for (int dy = 0; dy < scale; dy++)
                {
                    int rowOffset = (py0 + dy) * width * 4;
                    for (int dx = 0; dx < scale; dx++)
                    {
                        int idx = rowOffset + (px0 + dx) * 4;

                        bgra[idx] = 0x11;
                        bgra[idx + 1] = 0x11;
                        bgra[idx + 2] = 0x11;
                        bgra[idx + 3] = 0xFF;
                    }
                }
            }
        }

        var wb = new WriteableBitmap(width, height);
        using var stream = wb.PixelBuffer.AsStream();
        stream.Write(bgra, 0, bgra.Length);
        wb.Invalidate();
        return wb;
    }
}
