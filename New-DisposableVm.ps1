<#
.SYNOPSIS
  Startet eine Wegwerf-Linux-VM (Ubuntu 24.04) mit QEMU. Funktioniert auch unter Windows Home.

.DESCRIPTION
  - Basis-Image (Ubuntu Cloud Image) wird einmal geladen, SHA256 geprüft und gecacht.
  - Die VM nutzt ein Overlay-Image: Das Basis-Image bleibt unverändert.
  - Beim Beenden wird die VM komplett gelöscht, außer mit -Keep.
  - Kein Passwort: Der Benutzer "tester" wird automatisch angemeldet, SSH läuft über einen
    pro VM erzeugten Schlüssel und ist nur über localhost:<SshPort> erreichbar.

  - Mit -Desktop startet die VM mit grafischer Oberfläche (Xubuntu, Firefox). Beim ersten Mal wird
    dafür einmalig eine Vorlage eingerichtet und gecacht.

.EXAMPLE
  .\New-DisposableVm.ps1
  .\New-DisposableVm.ps1 -Desktop -Memory 4096 -DiskGB 20
  .\New-DisposableVm.ps1 -Memory 4096 -Cpus 4 -DiskGB 20
  .\New-DisposableVm.ps1 -Keep -Name test1
#>
[CmdletBinding()]
param(
    [ValidatePattern('^[a-zA-Z0-9-]{1,32}$')]
    [string]$Name = ('vm-' + (Get-Date -Format 'yyyyMMdd-HHmmss') + '-' + [guid]::NewGuid().ToString('N').Substring(0, 4)),

    [ValidateRange(512, 65536)]
    [int]$Memory = 2048,          # MB

    [ValidateRange(1, 64)]
    [int]$Cpus = 2,

    [ValidateRange(8, 1000)]
    [int]$DiskGB = 10,

    [ValidateRange(1024, 65535)]
    [int]$SshPort = 2222,

    [ValidateSet('auto', 'whpx', 'tcg')]
    [string]$Accel = 'auto',      # whpx = Hardwarebeschleunigung, tcg = Software (langsam)

    [switch]$Desktop,             # grafische Oberfläche statt nur Kommandozeile

    [string]$ConsoleLog,          # Konsole der VM in diese Datei statt ins Terminal schreiben

    [switch]$Headless,            # kein Fenster, nur Konsole
    [switch]$Keep                 # VM-Dateien nach Beenden behalten
)

$ErrorActionPreference = 'Stop'
$ProgressPreference    = 'SilentlyContinue'   # Invoke-WebRequest ist sonst sehr langsam

$BaseUrl  = 'https://cloud-images.ubuntu.com/noble/current'
$BaseName = 'noble-server-cloudimg-amd64.img'
$Root     = Join-Path $env:LOCALAPPDATA 'DisposableVMs'
$CacheDir = Join-Path $Root 'cache'
$VmDir    = Join-Path $Root $Name
$Language = if ((Get-Culture).TwoLetterISOLanguageName -eq 'de') { 'de' } else { 'us' }
$DesktopImage     = Join-Path $CacheDir "noble-desktop-v3-$Language.qcow2"
$DesktopMinDiskGB = 10            # Größe der Desktop-Vorlage, kleiner darf die VM-Disk nicht sein

# ---------------------------------------------------------------- Hilfsfunktionen

function Find-Tool([string]$exe) {
    $cmd = Get-Command $exe -ErrorAction SilentlyContinue
    if ($cmd) { return $cmd.Source }
    $p = Join-Path 'C:\Program Files\qemu' $exe
    if (Test-Path $p) { return $p }
    throw "$exe nicht gefunden. QEMU installieren: https://www.qemu.org/download/#windows (oder 'winget search qemu')."
}

function Test-Whpx([string]$qemu) {
    # Startet QEMU kurz mit WHPX, CPU angehalten (-S). Läuft der Prozess nach 3 s noch, funktioniert WHPX.
    $err = Join-Path $env:TEMP "whpx-probe-$PID.err"
    $p = Start-Process -FilePath $qemu `
        -ArgumentList '-accel whpx -machine q35 -display none -S -nodefaults -monitor none -serial none' `
        -PassThru -WindowStyle Hidden -RedirectStandardError $err
    Start-Sleep -Seconds 3
    $ok = -not $p.HasExited
    if ($ok) { Stop-Process -Id $p.Id -Force }
    else { Write-Verbose (Get-Content $err -Raw) }
    Remove-Item $err -ErrorAction SilentlyContinue
    return $ok
}

# Schreibt das von IMAPI2 gelieferte IStream in eine Datei (ISO erzeugen, ohne Zusatzsoftware)
if (-not ('IsoWriter' -as [type])) {
    Add-Type -TypeDefinition @'
using System;
using System.IO;
using System.Runtime.InteropServices;
using System.Runtime.InteropServices.ComTypes;
public static class IsoWriter {
    public static void Save(object comStream, string path) {
        IStream s = (IStream)comStream;
        IntPtr read = Marshal.AllocHGlobal(sizeof(int));
        try {
            byte[] buf = new byte[65536];
            using (FileStream fs = File.Create(path)) {
                while (true) {
                    s.Read(buf, buf.Length, read);
                    int n = Marshal.ReadInt32(read);
                    if (n <= 0) break;
                    fs.Write(buf, 0, n);
                }
            }
        } finally { Marshal.FreeHGlobal(read); }
    }
}
'@
}

function New-SeedIso([string]$sourceDir, [string]$isoPath) {
    $fsi = New-Object -ComObject IMAPI2FS.MsftFileSystemImage
    $fsi.FileSystemsToCreate = 3          # ISO9660 + Joliet
    $fsi.VolumeName = 'cidata'            # Label, den cloud-init erwartet
    $fsi.Root.AddTree($sourceDir, $false)
    $result = $fsi.CreateResultImage()
    [IsoWriter]::Save($result.ImageStream, $isoPath)
}

function Write-Utf8NoBom([string]$path, [string]$content) {
    [IO.File]::WriteAllText($path, $content, [Text.UTF8Encoding]::new($false))
}

function New-Overlay([string]$backing, [string]$path, [int]$sizeGB) {
    & $qemuImg create -f qcow2 -F qcow2 -b $backing $path "${sizeGB}G" | Out-Null
    if ($LASTEXITCODE -ne 0) { throw 'qemu-img konnte das Overlay nicht anlegen.' }
}

function New-CloudSeed([string]$dir, [string[]]$userData) {
    # Legt user-data/meta-data für cloud-init ab und gibt den Pfad der ISO zurück
    New-Item -ItemType Directory -Path $dir | Out-Null
    Write-Utf8NoBom (Join-Path $dir 'meta-data') ("instance-id: $Name-$([guid]::NewGuid())`nlocal-hostname: $Name`n")
    Write-Utf8NoBom (Join-Path $dir 'user-data') (($userData -join "`n") + "`n")
    New-SeedIso $dir "$dir.iso"
    return "$dir.iso"
}

function Get-RegionConfig {
    "keyboard: {layout: $Language}"
    if ($Language -eq 'de') { 'locale: de_DE.UTF-8'; 'timezone: Europe/Berlin' }
}

function New-DesktopImage {
    # Startet einmalig eine VM, installiert den Desktop und speichert das Ergebnis als Vorlage
    $disk    = Join-Path $VmDir 'desktop-build.qcow2'
    $done    = Join-Path $VmDir 'desktop-done.qcow2'
    $console = if ($ConsoleLog) { $ConsoleLog } else { Join-Path $VmDir 'desktop-build.log' }
    $langPackages = if ($Language -eq 'de') { 'language-pack-de language-pack-gnome-de' } else { '' }
    New-Overlay $base $disk $DesktopMinDiskGB

    $install = @"
#!/bin/bash
# Nicht direkt auf /dev/ttyS0 schreiben: Der Start der Login-Konsole dort würde das Skript abbrechen
set -ex
export DEBIAN_FRONTEND=noninteractive
apt-get update
# Grafiktreiber fehlen im schlanken Cloud-Kernel
apt-get install -y linux-modules-extra-`$(uname -r)
# python3-gi und GTK: für die gemeinsame Zwischenablage (Sync-Clipboard.ps1)
apt-get install -y xubuntu-desktop-minimal python3-gi gir1.2-gtk-3.0 $langPackages
snap wait system seed.loaded
snap install firefox
# Ohne Passwort gäbe es aus einer Bildschirmsperre kein Zurück
apt-get purge -y light-locker xfce4-screensaver update-notifier || true
mkdir -p /etc/lightdm/lightdm.conf.d /etc/polkit-1/rules.d
cat >/etc/lightdm/lightdm.conf.d/90-simplevm.conf <<EOF
[Seat:*]
autologin-user=tester
autologin-user-timeout=0
autologin-session=xubuntu
xserver-command=X -s 0 -dpms
EOF
# wie sudo ohne Passwort, nur für grafische Programme
cat >/etc/polkit-1/rules.d/10-simplevm.rules <<EOF
polkit.addRule(function(action, subject) { if (subject.user == "tester") return polkit.Result.YES; });
EOF
systemctl set-default graphical.target
# Das Netzwerk verwaltet der NetworkManager statt cloud-init und networkd, sonst zeigt sein Symbol "nicht verbunden".
# Die leere Datei hebt die Ubuntu-Voreinstellung auf, nach der er Kabelverbindungen ignoriert.
touch /etc/NetworkManager/conf.d/10-globally-managed-devices.conf
echo 'network: {config: disabled}' >/etc/cloud/cloud.cfg.d/99-simplevm-network.cfg
rm -f /etc/netplan/50-cloud-init.yaml
systemctl disable systemd-networkd.service systemd-networkd.socket systemd-networkd-wait-online.service
apt-get clean
cloud-init clean --logs --machine-id
fstrim -av
sync
echo SIMPLEVM-BUILD-OK
"@
    $seed = New-CloudSeed (Join-Path $VmDir 'build-seed') (@(
        '#cloud-config'
        'users:'
        '  - name: tester'
        '    sudo: ALL=(ALL) NOPASSWD:ALL'
        '    shell: /bin/bash'
        '    lock_passwd: true'
        Get-RegionConfig
        'write_files:'
        '  - path: /root/install-desktop.sh'
        '    permissions: "0700"'
        '    content: |'
        ($install -split "`r?`n" | ForEach-Object { "      $_" })
        'runcmd:'
        '  - /root/install-desktop.sh'
        'power_state: {mode: poweroff, delay: now}'
    ))
    $buildArgs = @(
        '-name', "$Name-build", '-machine', "q35,accel=$Accel", '-smp', $Cpus, '-m', $Memory
        '-drive', "if=virtio,format=qcow2,discard=unmap,file=$disk"
        '-cdrom', $seed
        '-netdev', 'user,id=net0', '-device', 'virtio-net-pci,netdev=net0'
        '-display', 'none', '-serial', "file:$console"
    )
    if ($Accel -eq 'tcg') { $buildArgs += @('-cpu', 'max') }
    & $qemu @buildArgs
    if (-not (Select-String -Path $console -Pattern 'SIMPLEVM-BUILD-OK' -Quiet)) {
        $tail = (Get-Content $console -Tail 15) -join "`n"
        throw "Der Desktop konnte nicht eingerichtet werden. Letzte Ausgaben:`n$tail"
    }
    Write-Host 'Speichere Desktop-Vorlage ...'
    & $qemuImg convert -O qcow2 $disk $done
    if ($LASTEXITCODE -ne 0) { throw 'qemu-img konnte die Desktop-Vorlage nicht speichern.' }
    Move-Item $done $DesktopImage     # erst jetzt sichtbar, damit nie eine halbe Vorlage benutzt wird
    Remove-Item $disk
    if ($ConsoleLog) { Clear-Content $ConsoleLog }
}

# Gegenstück zu Sync-Clipboard.ps1 in der VM: eine Zeile Base64 je kopiertem Text, in beide Richtungen
$ClipboardHelper = @'
import base64, sys, threading
import gi
gi.require_version("Gdk", "3.0")
gi.require_version("Gtk", "3.0")
from gi.repository import Gdk, GLib, Gtk

clipboard = Gtk.Clipboard.get(Gdk.SELECTION_CLIPBOARD)
last = None

def received(_, text):
    global last
    if text and text != last and len(text) <= 1000000:
        last = text
        print(base64.b64encode(text.encode()).decode(), flush=True)

def put(text):
    global last
    last = text
    clipboard.set_text(text, -1)

def read():
    for line in sys.stdin:
        GLib.idle_add(put, base64.b64decode(line).decode())
    GLib.idle_add(Gtk.main_quit)

clipboard.connect("owner-change", lambda c, _: c.request_text(received))
threading.Thread(target=read, daemon=True).start()
Gtk.main()
'@

# ---------------------------------------------------------------- Ablauf

$qemu    = Find-Tool 'qemu-system-x86_64.exe'
$qemuImg = Find-Tool 'qemu-img.exe'

if ($Accel -eq 'auto') {
    $Accel = if (Test-Whpx $qemu) { 'whpx' } else { 'tcg' }
}
if ($Accel -eq 'tcg') {
    Write-Warning 'Keine Hardwarebeschleunigung (WHPX). Die VM läuft langsam. Für WHPX: Windows-Feature "Windows-Hypervisor-Platform" aktivieren (Admin-PowerShell: DISM /Online /Enable-Feature /FeatureName:HypervisorPlatform /All, danach Neustart).'
}
Write-Host "Beschleunigung: $Accel"

if ($Desktop -and $DiskGB -lt $DesktopMinDiskGB) { throw "Mit -Desktop sind mindestens $DesktopMinDiskGB GB Disk nötig." }
if ($Desktop -and $Memory -lt 2048) { throw 'Mit -Desktop sind mindestens 2048 MB RAM nötig.' }
if (Test-Path $VmDir) { throw "VM '$Name' existiert bereits: $VmDir" }

New-Item -ItemType Directory -Force -Path $CacheDir | Out-Null
$base = Join-Path $CacheDir $BaseName

# 1) Basis-Image laden und prüfen (mit fertiger Desktop-Vorlage nicht nötig)
if (-not ($Desktop -and (Test-Path $DesktopImage))) {
    $sums = Join-Path $CacheDir 'SHA256SUMS'
    Invoke-WebRequest -Uri "$BaseUrl/SHA256SUMS" -OutFile $sums -UseBasicParsing
    $line = Select-String -Path $sums -Pattern ('\*?' + [regex]::Escape($BaseName) + '$') | Select-Object -First 1
    if (-not $line) { throw "Kein Prüfsummeneintrag für $BaseName gefunden." }
    $expected = $line.Line.Split(' ')[0]

    if (-not (Test-Path $base) -or ((Get-FileHash $base -Algorithm SHA256).Hash -ine $expected)) {
        Write-Host 'Lade Ubuntu-Cloud-Image (einmalig, ca. 600 MB) ...'
        Invoke-WebRequest -Uri "$BaseUrl/$BaseName" -OutFile $base -UseBasicParsing
        if ((Get-FileHash $base -Algorithm SHA256).Hash -ine $expected) {
            Remove-Item $base -Force
            throw 'Prüfsumme stimmt nicht. Download wurde verworfen.'
        }
    }
}

New-Item -ItemType Directory -Path $VmDir | Out-Null
try {
    # 2) Overlay-Disk (Basis bzw. Desktop-Vorlage bleibt unverändert)
    if ($Desktop -and -not (Test-Path $DesktopImage)) {
        Write-Host 'Richte Desktop ein (einmalig, dauert einige Minuten) ...'
        New-DesktopImage
    }
    $overlay = Join-Path $VmDir 'disk.qcow2'
    New-Overlay $(if ($Desktop) { $DesktopImage } else { $base }) $overlay $DiskGB

    # 3) cloud-init: Benutzer, SSH-Schlüssel, automatische Anmeldung, Tastatur
    $key = Join-Path $VmDir 'id_ed25519'
    # Start-Process, weil PowerShell 5.1 und 7 ein leeres Argument (-N "") unterschiedlich übergeben
    Start-Process ssh-keygen.exe -ArgumentList "-q -t ed25519 -N `"`" -C simplevm -f `"$key`"" -Wait -NoNewWindow
    if (-not (Test-Path "$key.pub")) { throw 'ssh-keygen konnte keinen Schlüssel anlegen.' }
    $pubKey = (Get-Content "$key.pub" -Raw).Trim()

    $seedIso = New-CloudSeed (Join-Path $VmDir 'seed') (@(
        '#cloud-config'
        "hostname: $Name"
        'ssh_pwauth: false'
        $(if ($Desktop) { Get-RegionConfig } else { "keyboard: {layout: $Language}" })
        'users:'
        '  - name: tester'
        '    sudo: ALL=(ALL) NOPASSWD:ALL'
        '    shell: /bin/bash'
        '    lock_passwd: true'
        '    ssh_authorized_keys:'
        "      - $pubKey"
        'write_files:'
        '  - path: /etc/systemd/system/getty@tty1.service.d/autologin.conf'
        '    content: |'
        '      [Service]'
        '      ExecStart='
        '      ExecStart=-/sbin/agetty --autologin tester --noclear %I $TERM'
        '  - path: /etc/systemd/system/serial-getty@ttyS0.service.d/autologin.conf'
        '    content: |'
        '      [Service]'
        '      ExecStart='
        '      ExecStart=-/sbin/agetty --autologin tester --keep-baud 115200,57600,38400,9600 %I $TERM'
        if ($Desktop) {
            '  - path: /usr/local/bin/simplevm-clipboard'
            '    content: |'
            ($ClipboardHelper -split "`r?`n" | ForEach-Object { "      $_" })
        }
        'runcmd:'
        '  - systemctl daemon-reload'
        '  - systemctl restart getty@tty1 serial-getty@ttyS0'
        'final_message: SIMPLEVM-READY'   # Signal für die Oberfläche
    ))

    # 4) QEMU starten
    $qemuArgs = @(
        '-name', $Name
        '-machine', "q35,accel=$Accel"
        '-smp', $Cpus
        '-m', $Memory
        '-drive', "if=virtio,format=qcow2,file=$overlay"
        '-cdrom', $seedIso
        '-netdev', "user,id=net0,hostfwd=tcp:127.0.0.1:$SshPort-:22"
        '-device', 'virtio-net-pci,netdev=net0'
        '-serial', $(if ($ConsoleLog) { "file:$ConsoleLog" } else { 'stdio' })
    )
    if ($Accel -eq 'tcg') { $qemuArgs += @('-cpu', 'max') }
    if ($Desktop) {
        # VGA statt virtio-vga: feste Auflösung, virtio-vga übernimmt sonst die kleine Startgröße des Fensters
        # usb-tablet: Maus bewegt sich frei zwischen VM und Windows
        $qemuArgs += @('-vga', 'none', '-device', 'VGA,xres=1280,yres=720',
                       '-device', 'qemu-xhci', '-device', 'usb-tablet')
        # Ton: nur Wiedergabe, die VM bekommt keinen Zugriff auf das Mikrofon
        $qemuArgs += @('-audiodev', 'dsound,id=snd', '-device', 'intel-hda', '-device', 'hda-output,audiodev=snd')
    }
    # Nicht 'sdl': Das Fenster friert ein, sobald Linux die Maus übernimmt und der Zeiger im Fenster steht
    if ($Headless) { $qemuArgs += @('-display', 'none') } else { $qemuArgs += @('-display', 'gtk,zoom-to-fit=off') }

    Write-Host ''
    Write-Host "VM '$Name': $Memory MB RAM, $Cpus CPU(s), $DiskGB GB Disk"
    Write-Host 'Login:  automatisch (Benutzer "tester", kein Passwort)'
    # Jede Wegwerf-VM hat einen neuen Host-Key, daher nicht in known_hosts merken (nur localhost)
    Write-Host "SSH:    ssh -i `"$key`" -p $SshPort -o StrictHostKeyChecking=no -o UserKnownHostsFile=NUL tester@127.0.0.1"
    Write-Host 'Beenden: In der VM "sudo poweroff" eingeben oder das Fenster schließen.'
    Write-Host ''

    if ($Desktop -and -not $Headless) {
        $clipboardSync = Start-Process powershell.exe -WindowStyle Hidden -PassThru -ArgumentList (
            "-NoProfile -ExecutionPolicy Bypass -STA -File `"$(Join-Path $PSScriptRoot 'Sync-Clipboard.ps1')`" " +
            "-Name $Name -SshPort $SshPort -KeyFile `"$key`" -OwnerPid $PID")
    }
    & $qemu @qemuArgs
    if ($LASTEXITCODE -ne 0) { Write-Warning "QEMU endete mit Code $LASTEXITCODE." }
}
finally {
    if ($clipboardSync -and -not $clipboardSync.HasExited) { Stop-Process -Id $clipboardSync.Id -Force }
    if ($Keep) {
        Write-Host "VM-Dateien bleiben erhalten: $VmDir"
    } else {
        Remove-Item -Recurse -Force $VmDir
        Write-Host "Wegwerf-VM '$Name' wurde gelöscht."
    }
}
