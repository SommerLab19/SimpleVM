# Gemeinsame Zwischenablage (nur Text) zwischen Windows und einer Desktop-VM, über deren SSH-Zugang.
# Wird von New-DisposableVm.ps1 im Hintergrund gestartet und endet mit ihm. QEMU für Windows kann das nicht selbst.
# Ausgetauscht wird nur, solange das VM-Fenster aktiv ist: Die VM sieht nicht alles, was in Windows kopiert wird,
# und kann die Windows-Zwischenablage nicht unbemerkt ändern.
param(
    [Parameter(Mandatory)][string]$Name,
    [Parameter(Mandatory)][int]$SshPort,
    [Parameter(Mandatory)][string]$KeyFile,
    [Parameter(Mandatory)][int]$OwnerPid
)
$ErrorActionPreference = 'Stop'
Add-Type -AssemblyName System.Windows.Forms
Add-Type -Namespace SimpleVm -Name Clip -MemberDefinition @'
[DllImport("user32.dll")] public static extern uint GetClipboardSequenceNumber();
[DllImport("user32.dll")] public static extern IntPtr GetForegroundWindow();
[DllImport("user32.dll", CharSet = CharSet.Unicode)] public static extern int GetWindowText(IntPtr window, System.Text.StringBuilder text, int size);
'@

$MaxChars = 1000000
# So markieren Passwortmanager Inhalte, die andere Programme nicht mitlesen sollen
$PrivateFormats = 'ExcludeClipboardContentFromMonitorProcessing', 'Clipboard Viewer Ignore'

function Test-VmActive {
    $title = New-Object Text.StringBuilder 256
    [void][SimpleVm.Clip]::GetWindowText([SimpleVm.Clip]::GetForegroundWindow(), $title, 256)
    return $title.ToString() -like "QEMU ($Name*"
}

function Get-WindowsText {
    $data = [Windows.Forms.Clipboard]::GetDataObject()
    if ($null -eq $data) { return '' }
    foreach ($f in $PrivateFormats) { if ($data.GetDataPresent($f)) { return '' } }
    return ([string]$data.GetData([Windows.Forms.DataFormats]::UnicodeText)).Replace("`r`n", "`n")
}

function Connect-Vm {
    $info = New-Object Diagnostics.ProcessStartInfo 'ssh.exe'
    $info.Arguments = "-T -i `"$KeyFile`" -p $SshPort -o BatchMode=yes -o StrictHostKeyChecking=no -o UserKnownHostsFile=NUL " +
        '-o LogLevel=ERROR -o ConnectTimeout=5 tester@127.0.0.1 "DISPLAY=:0 python3 /usr/local/bin/simplevm-clipboard"'
    $info.UseShellExecute = $false; $info.CreateNoWindow = $true
    $info.RedirectStandardInput = $true; $info.RedirectStandardOutput = $true
    return [Diagnostics.Process]::Start($info)
}

$ssh = $null; $read = $null
$last = ''            # zuletzt ausgetauschter Text, verhindert ein Hin und Her
$sequence = 0         # Stand der Windows-Zwischenablage, der schon behandelt ist
$lastActive = [DateTime]::MinValue

try {
    while ((Get-Process -Id $OwnerPid -ErrorAction SilentlyContinue) -and (Test-Path $KeyFile)) {
        if ($null -eq $ssh -or $ssh.HasExited) {
            # VM startet noch, oder ihr Desktop wurde neu gestartet
            Start-Sleep -Seconds 2
            $ssh = Connect-Vm
            $read = $ssh.StandardOutput.ReadLineAsync()
            $sequence = 0; $last = ''
        }
        $active = Test-VmActive
        if ($active) { $lastActive = Get-Date }
        try {
            # VM -> Windows. Die 2 Sekunden erlauben, direkt nach dem Kopieren das Fenster zu wechseln.
            if ($read.IsCompleted) {
                $line = $read.Result
                if ($null -eq $line) { $ssh.WaitForExit(2000) | Out-Null; continue }
                $read = $ssh.StandardOutput.ReadLineAsync()
                $text = [Text.Encoding]::UTF8.GetString([Convert]::FromBase64String($line))
                if ($text -and $text -cne $last -and ((Get-Date) - $lastActive).TotalSeconds -lt 2) {
                    [Windows.Forms.Clipboard]::SetText($text.Replace("`n", "`r`n"))
                    $last = $text
                    $sequence = [SimpleVm.Clip]::GetClipboardSequenceNumber()
                }
            }
            # Windows -> VM
            $now = [SimpleVm.Clip]::GetClipboardSequenceNumber()
            if ($active -and $now -ne $sequence) {
                $text = Get-WindowsText
                $sequence = $now
                if ($text -and $text -cne $last -and $text.Length -le $MaxChars) {
                    $ssh.StandardInput.WriteLine([Convert]::ToBase64String([Text.Encoding]::UTF8.GetBytes($text)))
                    $ssh.StandardInput.Flush()
                    $last = $text
                }
            }
        }
        catch { }     # Zwischenablage gerade von einem anderen Programm belegt oder Verbindung weg: nächste Runde
        Start-Sleep -Milliseconds 150
    }
}
finally {
    if ($ssh -and -not $ssh.HasExited) { $ssh.Kill() }
}
