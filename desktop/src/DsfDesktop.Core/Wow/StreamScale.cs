using System;
using System.Collections.Generic;
using System.Globalization;
using DsfDesktop.GameLog;

namespace DsfDesktop.Wow
{
    public static class StreamScale
    {
        // TapPad.lua v1: only the active add-on's short-lived strip. Never
        // accept click coordinates or a scale value from a game log line.
        public static PadBatch Reply(LogEvent request, IReadOnlyDictionary<string, string> scale,
                                     DateTime localNow, Func<bool> connected)
        {
            if (request == null || request.Kind != LogEventKind.Doc || scale == null || connected == null ||
                !scale.TryGetValue("useUiScale", out var use) || use != "1" ||
                !scale.TryGetValue("uiScale", out var text) || !WowConfig.UiScaleValue(text) ||
                !decimal.TryParse(text, NumberStyles.AllowDecimalPoint, CultureInfo.InvariantCulture, out var value) ||
                value < 0.64m || value > 1.15m) return null;
            var age = WcbAssembler.GameTimeOf(localNow) - request.GameTime;
            if (age < -50 || age > 1000 || request.Text == null || request.Text.Length > 128) return null;
            var doc = Json.ReadObject(request.Text);
            if (doc.Str("type") != "scale_request" || doc.Long("v") != 1) return null;
            var w = doc.Long("pw");
            var h = doc.Long("ph");
            if (w < 640 || w > 16384 || h < 360 || h > 16384) return null;
            var n = (int)decimal.Round(value * 10000m) - 6400;
            int a = n / 324, b = n / 18 % 18, c = n % 18;
            var taps = new List<PadClick.Tap>();
            foreach (int d in new[] { a, b, c, (a + b + c) % 18 })
                taps.Add(new PadClick.Tap { X = (w - 240) / 2 + (45 + d) * 6 + 3.5, Y = 25.5 + taps.Count * 2, WaitMs = 30 });
            var now = DateTime.UtcNow;
            return new PadBatch {
                Pw = w, Ph = h, At = now, Id = -request.Seq, Taps = taps,
                StillCurrent = () => (DateTime.UtcNow - now).TotalMilliseconds + age < 1500 && connected()
            };
        }
    }
}
