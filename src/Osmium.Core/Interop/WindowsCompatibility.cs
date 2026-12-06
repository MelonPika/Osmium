namespace Osmium.Core.Interop;

public static class WindowsCompatibility
{
    public static bool SupportsPrivacyScreen { get; } = OperatingSystem.IsWindowsVersionAtLeast(10, 0, 19041);
    public static bool SupportsVirtualDisplay { get; } = OperatingSystem.IsWindowsVersionAtLeast(10, 0, 18362);
}
