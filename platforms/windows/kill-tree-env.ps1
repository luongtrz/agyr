param(
  [Parameter(Mandatory = $true)]
  [string]$Tag
)

$code = @'
using System;
using System.Runtime.InteropServices;
using System.Text;

public class AgyProcEnv {
    [DllImport("kernel32.dll", SetLastError = true)]
    public static extern IntPtr OpenProcess(uint access, bool inherit, int pid);
    [DllImport("kernel32.dll", SetLastError = true)]
    public static extern bool CloseHandle(IntPtr h);
    [DllImport("kernel32.dll", SetLastError = true)]
    public static extern bool ReadProcessMemory(IntPtr h, IntPtr addr, byte[] buf, int size, out IntPtr read);
    [DllImport("ntdll.dll")]
    public static extern int NtQueryInformationProcess(IntPtr h, int cls, ref PBI pbi, int len, out int retLen);

    [StructLayout(LayoutKind.Sequential)]
    public struct PBI {
        public IntPtr Reserved1;
        public IntPtr PebBaseAddress;
        public IntPtr Reserved2_0;
        public IntPtr Reserved2_1;
        public IntPtr UniqueProcessId;
        public IntPtr InheritedFromUniqueProcessId;
    }

    public static string GetEnv(int pid) {
        // PROCESS_QUERY_INFORMATION (0x0400) | PROCESS_VM_READ (0x0010)
        IntPtr h = OpenProcess(0x0410, false, pid);
        if (h == IntPtr.Zero) return null;
        try {
            PBI pbi = new PBI();
            int retLen;
            if (NtQueryInformationProcess(h, 0, ref pbi, Marshal.SizeOf(pbi), out retLen) != 0) return null;
            if (pbi.PebBaseAddress == IntPtr.Zero) return null;
            byte[] ptrBuf = new byte[8];
            IntPtr r;
            if (!ReadProcessMemory(h, IntPtr.Add(pbi.PebBaseAddress, 0x20), ptrBuf, 8, out r)) return null;
            IntPtr procParams = (IntPtr)BitConverter.ToInt64(ptrBuf, 0);
            if (procParams == IntPtr.Zero) return null;
            if (!ReadProcessMemory(h, IntPtr.Add(procParams, 0x80), ptrBuf, 8, out r)) return null;
            IntPtr envPtr = (IntPtr)BitConverter.ToInt64(ptrBuf, 0);
            if (envPtr == IntPtr.Zero) return null;
            byte[] sizeBuf = new byte[8];
            long envSize = 65536;
            if (ReadProcessMemory(h, IntPtr.Add(procParams, 0x3F0), sizeBuf, 8, out r)) {
                long s = BitConverter.ToInt64(sizeBuf, 0);
                if (s > 0 && s <= 2 * 1024 * 1024) envSize = s;
            }
            byte[] envBuf = new byte[(int)envSize];
            if (!ReadProcessMemory(h, envPtr, envBuf, envBuf.Length, out r)) return null;
            return Encoding.Unicode.GetString(envBuf, 0, (int)r);
        } finally {
            CloseHandle(h);
        }
    }
}
'@

$dll = Join-Path ([IO.Path]::GetTempPath()) "agy-proc-env-v1.dll"
if (-not (Test-Path $dll)) {
  $tmpDll = Join-Path ([IO.Path]::GetTempPath()) ("agy-proc-env-" + $PID + ".dll")
  try {
    Add-Type -TypeDefinition $code -OutputAssembly $tmpDll -ErrorAction Stop
    Move-Item -Path $tmpDll -Destination $dll -Force -ErrorAction SilentlyContinue
  } catch {
    Remove-Item -Path $tmpDll -Force -ErrorAction SilentlyContinue
  }
}
if (Test-Path $dll) {
  Add-Type -Path $dll
} else {
  Add-Type -TypeDefinition $code
}
$needle = "AGY_RUN_TREE_ID=$Tag`0"
$selfPid = $PID
foreach ($p in Get-Process) {
  if ($p.Id -eq $selfPid -or $p.Id -le 4) { continue }
  $envStr = [AgyProcEnv]::GetEnv($p.Id)
  if ($envStr -and $envStr.Contains($needle)) {
    Stop-Process -Id $p.Id -Force -ErrorAction SilentlyContinue
  }
}
