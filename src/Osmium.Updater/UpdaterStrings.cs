using System.Globalization;
using System.IO;
using System.Xml.Linq;

namespace Osmium.Updater;

internal static class UpdaterStrings
{
    private static readonly IReadOnlyDictionary<string, string> Values = Load();

    public static string Get(string key) => Values.TryGetValue(key, out string? value) ? value : key;

    public static string Format(string key, params object[] args) => string.Format(CultureInfo.CurrentUICulture, Get(key), args);

    private static Dictionary<string, string> Load()
    {
        var language = CultureInfo.CurrentUICulture.TwoLetterISOLanguageName == "zh" ? "zh-CN" : "en-US";
        using var stream = typeof(UpdaterStrings).Assembly.GetManifestResourceStream("Osmium.Updater.Strings." + language);
        if (stream == null) throw new InvalidDataException();
        return XDocument.Load(stream).Root!.Elements("data").Where(element =>
            ((string?)element.Attribute("name"))?.StartsWith("FastUpdate_", StringComparison.Ordinal) == true)
            .ToDictionary(element => (string)element.Attribute("name")!, element => (string?)element.Element("value") ?? "");
    }
}
