#requires -Version 5.1
<#
.SYNOPSIS
    Runs the cstimer_module bundle in a Windows IActiveScript engine.

.DESCRIPTION
    jscript9Legacy.dll and jscript.dll are the two in-box COM script engines.
    The probe drives the same shim, bundle and 206-type sweep as the Rust
    probes, so its output can be diffed against node-reference.cjs.

    Both engines expose ES3 to a bare IActiveScript host. On Windows 11 26100
    the bundle is rejected at `f.delete(m)` (line 15, column ~325): an ES3
    parser does not allow a reserved word as a property name. IE11's ES5
    engine is only reachable through mshtml, whose document mode supplies the
    language version; it is not hostable as a plain script engine.

    The CLSID defaults to jscript9Legacy; pass JScript 5.8 with
    -Clsid '{F414C260-6AC0-11CF-B6D1-00AA00BBBB58}'.

.EXAMPLE
    powershell -ExecutionPolicy Bypass -File tools/rust-embed/probe-active-script.ps1 `
        -Out C:\Users\me\jscript9-dump.txt
#>

param(
  [string]$Clsid = '6F54557F-7D6E-4FAD-8AA3-7907EB385A2F',
  # -1 leaves the engine's default alone; 0,1,2 are DEFAULT/5.7/5.8.
  [int]$LanguageVersion = -1,
  # IActiveScriptSite::GetDocVersionString; IE's document mode by another name.
  [string]$DocVersion = '1.0',
  [string]$Shim = '',
  [string]$Sweep = '',
  [string]$Types = '',
  [string]$Bundle = '',
  # When set, the sweep's return value is written here as UTF-8 without a BOM.
  [string]$Out = ''
)

if (!$Shim)  { $Shim  = Join-Path $PSScriptRoot 'shim.js' }
if (!$Sweep) { $Sweep = Join-Path $PSScriptRoot 'sweep.js' }
if (!$Types) { $Types = Join-Path $PSScriptRoot 'types.json' }
if (!$Bundle) {
    $Bundle = Join-Path (Resolve-Path (Join-Path $PSScriptRoot '..\..')).Path 'vendor\cstimer_module.js'
}

$ErrorActionPreference = 'Stop'

if (-not [Environment]::Is64BitProcess) {
  throw 'Run this in 64-bit Windows PowerShell.'
}

$source = @'
using System;
using System.Diagnostics;
using System.Globalization;
using System.IO;
using System.Text;
using System.Runtime.InteropServices;
using System.Threading;

public enum J9ProbeScriptState
{
    Uninitialized = 0,
    Started = 1,
    Connected = 2,
    Disconnected = 3,
    Closed = 4,
    Initialized = 5
}

[StructLayout(LayoutKind.Sequential, CharSet = CharSet.Unicode)]
public struct J9ProbeExceptionInfo
{
    public ushort wCode;
    public ushort wReserved;
    [MarshalAs(UnmanagedType.BStr)] public string bstrSource;
    [MarshalAs(UnmanagedType.BStr)] public string bstrDescription;
    [MarshalAs(UnmanagedType.BStr)] public string bstrHelpFile;
    public uint dwHelpContext;
    public IntPtr pvReserved;
    public IntPtr pfnDeferredFillIn;
    public int scode;
}

[ComImport]
[Guid("BB1A2AE1-A4F9-11CF-8F20-00805F2CD064")]
[InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
public interface J9IActiveScript
{
    void SetScriptSite([MarshalAs(UnmanagedType.Interface)] J9IActiveScriptSite site);
    void GetScriptSite(ref Guid iid, [MarshalAs(UnmanagedType.IUnknown)] out object site);
    void SetScriptState(J9ProbeScriptState state);
    void GetScriptState(out J9ProbeScriptState state);
    void Close();
}

[ComImport]
[Guid("4954E0D0-FBC7-11D1-8410-006008C3FBFC")]
[InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
public interface J9IActiveScriptProperty
{
    void GetProperty(uint property, IntPtr index, out object value);
    void SetProperty(uint property, IntPtr index, ref object value);
}

[ComImport]
[Guid("C7EF7658-E1EE-480E-97EA-D52CB4D76D17")]
[InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
public interface J9IActiveScriptParse64
{
    void InitNew();

    void AddScriptlet(
        [MarshalAs(UnmanagedType.LPWStr)] string defaultName,
        [MarshalAs(UnmanagedType.LPWStr)] string code,
        [MarshalAs(UnmanagedType.LPWStr)] string itemName,
        [MarshalAs(UnmanagedType.LPWStr)] string subItemName,
        [MarshalAs(UnmanagedType.LPWStr)] string eventName,
        [MarshalAs(UnmanagedType.LPWStr)] string delimiter,
        ulong sourceContextCookie,
        uint startingLineNumber,
        uint flags,
        [MarshalAs(UnmanagedType.BStr)] out string name,
        out J9ProbeExceptionInfo exceptionInfo);

    void ParseScriptText(
        [MarshalAs(UnmanagedType.LPWStr)] string code,
        [MarshalAs(UnmanagedType.LPWStr)] string itemName,
        [MarshalAs(UnmanagedType.IUnknown)] object context,
        [MarshalAs(UnmanagedType.LPWStr)] string delimiter,
        ulong sourceContextCookie,
        uint startingLineNumber,
        uint flags,
        [MarshalAs(UnmanagedType.Struct)] out object result,
        out J9ProbeExceptionInfo exceptionInfo);
}

[ComImport]
[Guid("EAE1BA61-A4ED-11CF-8F20-00805F2CD064")]
[InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
public interface J9IActiveScriptError
{
    void GetExceptionInfo(out J9ProbeExceptionInfo exceptionInfo);
    void GetSourcePosition(out uint sourceContext, out uint lineNumber, out int characterPosition);
    void GetSourceLineText([MarshalAs(UnmanagedType.BStr)] out string sourceLine);
}

[Guid("DB01A1E3-A42B-11CF-8F20-00805F2CD064")]
[InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
[ComVisible(true)]
public interface J9IActiveScriptSite
{
    void GetLCID(out uint lcid);

    void GetItemInfo(
        [MarshalAs(UnmanagedType.LPWStr)] string name,
        uint returnMask,
        [MarshalAs(UnmanagedType.IUnknown)] out object item,
        out IntPtr typeInfo);

    void GetDocVersionString([MarshalAs(UnmanagedType.BStr)] out string version);
    void OnScriptTerminate(ref object result, ref J9ProbeExceptionInfo exceptionInfo);
    void OnStateChange(J9ProbeScriptState state);
    void OnScriptError([MarshalAs(UnmanagedType.Interface)] J9IActiveScriptError error);
    void OnEnterScript();
    void OnLeaveScript();
}

[ComVisible(true)]
[ClassInterface(ClassInterfaceType.None)]
public sealed class J9ProbeScriptSite : J9IActiveScriptSite
{
    public string LastScriptError;

    public void GetLCID(out uint lcid)
    {
        lcid = (uint)CultureInfo.CurrentCulture.LCID;
    }

    public void GetItemInfo(string name, uint returnMask, out object item, out IntPtr typeInfo)
    {
        item = null;
        typeInfo = IntPtr.Zero;
        throw new COMException("The probe exposes no named items.", unchecked((int)0x80004001));
    }

    public string DocVersion = "1.0";

    public void GetDocVersionString(out string version)
    {
        version = DocVersion;
    }

    public void OnScriptTerminate(ref object result, ref J9ProbeExceptionInfo exceptionInfo) { }
    public void OnStateChange(J9ProbeScriptState state) { }

    public void OnScriptError(J9IActiveScriptError error)
    {
        try
        {
            J9ProbeExceptionInfo info;
            error.GetExceptionInfo(out info);
            uint context;
            uint line;
            int column;
            try
            {
                error.GetSourcePosition(out context, out line, out column);
                LastScriptError = info.bstrDescription + " (line " + line + ", column " + column + ")";
            }
            catch
            {
                LastScriptError = info.bstrDescription;
            }
        }
        catch { }
    }

    public void OnEnterScript() { }
    public void OnLeaveScript() { }
}

public static class JScript9LegacyProbe
{
    [DllImport("ole32.dll")]
    private static extern int CoInitializeEx(IntPtr reserved, uint coInit);

    [DllImport("ole32.dll")]
    private static extern void CoUninitialize();

    private const uint COINIT_APARTMENTTHREADED = 0x2;
    private const uint SCRIPTTEXT_ISEXPRESSION = 0x20;

    public static void Run(string clsidText, int languageVersion, string docVersion,
        string shimPath, string sweepPath, string typesPath, string bundlePath, string outPath)
    {
        Exception failure = null;

        Thread worker = new Thread(delegate()
        {
            int hr = CoInitializeEx(IntPtr.Zero, COINIT_APARTMENTTHREADED);
            if (hr < 0)
            {
                failure = Marshal.GetExceptionForHR(hr);
                return;
            }

            try
            {
                RunOnComThread(clsidText, languageVersion, docVersion,
                    shimPath, sweepPath, typesPath, bundlePath, outPath);
            }
            catch (Exception ex)
            {
                failure = ex;
            }
            finally
            {
                CoUninitialize();
            }
        });

        worker.SetApartmentState(ApartmentState.STA);
        worker.Start();
        worker.Join();

        if (failure != null)
            throw new Exception("The JScript 9 COM probe failed.", failure);
    }

    private static object Evaluate(J9IActiveScriptParse64 parser, string expression)
    {
        object result;
        J9ProbeExceptionInfo exceptionInfo;

        parser.ParseScriptText(
            expression, null, null, null, 0, 0,
            SCRIPTTEXT_ISEXPRESSION, out result, out exceptionInfo);

        return result;
    }

    private static object Execute(J9IActiveScriptParse64 parser, string program)
    {
        object result;
        J9ProbeExceptionInfo exceptionInfo;

        parser.ParseScriptText(
            program, null, null, null, 0, 0,
            0, out result, out exceptionInfo);

        return result;
    }

    private static void ReportError(J9ProbeScriptSite site)
    {
        if (site.LastScriptError != null)
        {
            Console.WriteLine("Script error: " + site.LastScriptError);
            site.LastScriptError = null;
        }
    }

    private static void RunOnComThread(string clsidText, int languageVersion, string docVersion,
        string shimPath, string sweepPath, string typesPath, string bundlePath, string outPath)
    {
        Guid clsid = new Guid(clsidText);
        Type comType = Type.GetTypeFromCLSID(clsid, true);
        object instance = null;
        J9IActiveScript engine = null;
        J9ProbeScriptSite site = new J9ProbeScriptSite();
        site.DocVersion = docVersion;

        try
        {
            instance = Activator.CreateInstance(comType);
            engine = (J9IActiveScript)instance;
            Console.WriteLine("Activated IActiveScript for CLSID " + clsid);

            J9IActiveScriptParse64 parser = (J9IActiveScriptParse64)instance;
            Console.WriteLine("Acquired IActiveScriptParse64");

            engine.SetScriptSite(site);

            // jscript9Legacy defaults to ES3 for document compatibility. IE9+
            // switches by document mode and by this versioning property.
            const uint SCRIPTPROP_INVOKEVERSIONING = 0x4000;
            Console.WriteLine("Doc version -> " + docVersion);
            if (languageVersion >= 0)
            {
                J9IActiveScriptProperty properties = (J9IActiveScriptProperty)instance;
                object version = languageVersion;
                try
                {
                    properties.SetProperty(SCRIPTPROP_INVOKEVERSIONING, IntPtr.Zero, ref version);
                    Console.WriteLine("Language version -> " + languageVersion + " (before InitNew)");
                }
                catch (Exception ex)
                {
                    Console.WriteLine("Language version could not be set: " + ex.Message);
                }
            }

            parser.InitNew();
            engine.SetScriptState(J9ProbeScriptState.Started);

            Console.WriteLine("Feature types (JSON | Array.isArray | Object.keys | globalThis):");
            Console.WriteLine(Convert.ToString(Evaluate(
                parser,
                "typeof JSON + ' | ' + typeof Array.isArray + ' | ' + typeof Object.keys + ' | ' + typeof globalThis")));

            Console.WriteLine("JSON stringify:");
            Console.WriteLine(Convert.ToString(Evaluate(
                parser,
                "typeof JSON === 'object' ? JSON.stringify({answer: 42}) : 'JSON missing'")));

            Console.WriteLine("Array.isArray:");
            Console.WriteLine(Convert.ToString(Evaluate(
                parser,
                "typeof Array.isArray === 'function' ? Array.isArray([1,2,3]) : 'Array.isArray missing'")));

            Console.WriteLine("Object.keys:");
            Console.WriteLine(Convert.ToString(Evaluate(
                parser,
                "typeof Object.keys === 'function' ? Object.keys({a:1}).join(',') : 'Object.keys missing'")));

            ReportError(site);

            Console.WriteLine("Loading the host shim...");
            Console.WriteLine(Convert.ToString(Evaluate(parser, File.ReadAllText(shimPath))));
            ReportError(site);

            Console.WriteLine("Evaluating cstimer_module.js (" + new FileInfo(bundlePath).Length + " bytes)...");
            Stopwatch watch = Stopwatch.StartNew();
            try
            {
                Execute(parser, File.ReadAllText(bundlePath));
                Console.WriteLine("bundle evaluated in " + watch.ElapsedMilliseconds + "ms");
            }
            catch (Exception ex)
            {
                Console.WriteLine("bundle FAILED after " + watch.ElapsedMilliseconds + "ms: " + ex.Message);
                ReportError(site);
                return;
            }
            ReportError(site);

            string sweepProgram = File.ReadAllText(sweepPath).Replace(
                "__TYPES__", File.ReadAllText(typesPath));
            Console.WriteLine("Running the 206-type sweep...");
            watch.Restart();
            try
            {
                string dump = Convert.ToString(Evaluate(parser, sweepProgram));
                Console.WriteLine("sweep took " + watch.ElapsedMilliseconds + "ms");
                if (!String.IsNullOrEmpty(outPath))
                {
                    File.WriteAllText(outPath, dump, new UTF8Encoding(false));
                    Console.WriteLine("wrote " + outPath + " (" + dump.Length + " chars)");
                }
                else
                {
                    Console.WriteLine(dump);
                }
            }
            catch (Exception ex)
            {
                Console.WriteLine("sweep FAILED after " + watch.ElapsedMilliseconds + "ms: " + ex.Message);
            }
            ReportError(site);
        }
        finally
        {
            if (engine != null)
            {
                try { engine.Close(); }
                catch { }
            }

            if (instance != null && Marshal.IsComObject(instance))
                Marshal.FinalReleaseComObject(instance);
        }
    }
}
'@

$suffix = [Guid]::NewGuid().ToString('N')
@(
  'J9ProbeScriptState',
  'J9ProbeExceptionInfo',
  'J9IActiveScriptParse64',
  'J9IActiveScriptError',
  'J9IActiveScriptSite',
  'J9IActiveScript',
  'J9ProbeScriptSite',
  'JScript9LegacyProbe'
) | ForEach-Object {
  $source = $source.Replace($_, "$_$suffix")
}

Add-Type -TypeDefinition $source -Language CSharp
$runnerName = "JScript9LegacyProbe$suffix"
$runnerType = [AppDomain]::CurrentDomain.GetAssemblies() |
  ForEach-Object { $_.GetType($runnerName, $false) } |
  Where-Object { $null -ne $_ } |
  Select-Object -First 1

if ($null -eq $runnerType) {
  throw "Could not find the compiled probe type $runnerName."
}

try {
  $runnerType.GetMethod('Run').Invoke($null, [object[]]@(
    $Clsid, $LanguageVersion, $DocVersion,
    $Shim, $Sweep, $Types, $Bundle, $Out))
} catch {
  $e = $_.Exception
  while ($null -ne $e) {
    Write-Output '----'
    Write-Output "Type: $($e.GetType().FullName)"
    Write-Output "Message: $($e.Message)"
    if ($e -is [System.Runtime.InteropServices.COMException]) {
      Write-Output ("COM HRESULT: 0x{0:X8}" -f $e.ErrorCode)
    }
    $e = $e.InnerException
  }
  throw
}
