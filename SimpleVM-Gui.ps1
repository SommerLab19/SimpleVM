# Kleine Oberfläche für New-DisposableVm.ps1. Start per Doppelklick auf SimpleVM.cmd.
# Farben, Cosmo und Über-Fenster folgen PhotoImport by Cosmo.
$ErrorActionPreference = 'Stop'
Add-Type -AssemblyName PresentationFramework, PresentationCore, WindowsBase, System.Drawing

$Version  = '0.1.0'
$WebPage  = 'https://github.com/SommerLab19/SimpleVM'
$Script   = Join-Path $PSScriptRoot 'New-DisposableVm.ps1'
$Pictures = Join-Path $PSScriptRoot 'assets\cosmo'
$Root     = Join-Path $env:LOCALAPPDATA 'DisposableVMs'
$vm       = $null      # laufende VM: Name, Port, Process, Log, Ready, Desktop, Started

Add-Type -Namespace SimpleVm -Name Native -MemberDefinition @'
[DllImport("dwmapi.dll")] public static extern int DwmSetWindowAttribute(IntPtr window, int attribute, ref int value, int size);
[DllImport("shell32.dll", CharSet = CharSet.Unicode)] public static extern int SetCurrentProcessExplicitAppUserModelID(string id);
'@
[void][SimpleVm.Native]::SetCurrentProcessExplicitAppUserModelID('SommerLab19.SimpleVM')   # eigenes Symbol in der Taskleiste

# ---------------------------------------------------------------- Farben (hell/dunkel wie Windows)

$light = @{ Page = '#F4F6F9'; Card = '#FFFFFF'; Field = '#FFFFFF'; Ink = '#1F2A37'; Muted = '#64717F'; Line = '#D8DEE6'
            Accent = '#2F6FDB'; AccentInk = '#FFFFFF'; Soft = '#E4ECF8'; SkyTop = '#EAF2FC'; SkyBottom = '#D3E3F6' }
$dark  = @{ Page = '#15181D'; Card = '#1E2228'; Field = '#252A32'; Ink = '#E8ECF1'; Muted = '#98A3B0'; Line = '#363D47'
            Accent = '#5B9BF3'; AccentInk = '#0D1726'; Soft = '#2B3440'; SkyTop = '#1B2230'; SkyBottom = '#2A3850' }
$personalize = Get-ItemProperty 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Themes\Personalize' -ErrorAction SilentlyContinue
$isDark = $null -ne $personalize.AppsUseLightTheme -and $personalize.AppsUseLightTheme -eq 0
$theme  = if ($isDark) { $dark } else { $light }

$styles = @'
<ResourceDictionary xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation" xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml">
  <Style x:Key="Focus"><Setter Property="Control.Template"><Setter.Value><ControlTemplate>
    <Border Margin="-2" CornerRadius="7" BorderThickness="2" BorderBrush="{DynamicResource Accent}" Opacity="0.6"/>
  </ControlTemplate></Setter.Value></Setter></Style>
  <Style TargetType="Button">
    <Setter Property="Background" Value="{DynamicResource Card}"/>
    <Setter Property="Foreground" Value="{DynamicResource Ink}"/>
    <Setter Property="BorderBrush" Value="{DynamicResource Line}"/>
    <Setter Property="Height" Value="34"/>
    <Setter Property="Padding" Value="12,0"/>
    <Setter Property="FocusVisualStyle" Value="{StaticResource Focus}"/>
    <Setter Property="Template"><Setter.Value><ControlTemplate TargetType="Button">
      <Grid>
        <Border CornerRadius="6" Background="{TemplateBinding Background}" BorderBrush="{TemplateBinding BorderBrush}" BorderThickness="1"/>
        <Border x:Name="Glow" CornerRadius="6" Background="{DynamicResource Ink}" Opacity="0"/>
        <ContentPresenter HorizontalAlignment="Center" VerticalAlignment="Center" Margin="{TemplateBinding Padding}"/>
      </Grid>
      <ControlTemplate.Triggers>
        <Trigger Property="IsMouseOver" Value="True"><Setter TargetName="Glow" Property="Opacity" Value="0.07"/></Trigger>
        <Trigger Property="IsPressed" Value="True"><Setter TargetName="Glow" Property="Opacity" Value="0.15"/></Trigger>
        <Trigger Property="IsEnabled" Value="False"><Setter Property="Opacity" Value="0.42"/></Trigger>
      </ControlTemplate.Triggers>
    </ControlTemplate></Setter.Value></Setter>
  </Style>
  <Style x:Key="Primary" TargetType="Button" BasedOn="{StaticResource {x:Type Button}}">
    <Setter Property="Background" Value="{DynamicResource Accent}"/>
    <Setter Property="BorderBrush" Value="{DynamicResource Accent}"/>
    <Setter Property="Foreground" Value="{DynamicResource AccentInk}"/>
    <Setter Property="FontWeight" Value="SemiBold"/>
  </Style>
  <Style x:Key="Quiet" TargetType="Button">
    <Setter Property="Foreground" Value="{DynamicResource Muted}"/>
    <Setter Property="FontSize" Value="11.5"/>
    <Setter Property="Cursor" Value="Hand"/>
    <Setter Property="FocusVisualStyle" Value="{StaticResource Focus}"/>
    <Setter Property="Template"><Setter.Value><ControlTemplate TargetType="Button">
      <Border Background="Transparent" Padding="2,0"><TextBlock x:Name="Label" Text="{TemplateBinding Content}"/></Border>
      <ControlTemplate.Triggers><Trigger Property="IsMouseOver" Value="True"><Setter TargetName="Label" Property="TextDecorations" Value="Underline"/></Trigger></ControlTemplate.Triggers>
    </ControlTemplate></Setter.Value></Setter>
  </Style>
  <!-- Zahlenfeld: Minus, Wert, Plus -->
  <Style x:Key="Step" TargetType="RepeatButton">
    <Setter Property="Foreground" Value="{DynamicResource Muted}"/>
    <Setter Property="Width" Value="28"/>
    <Setter Property="Focusable" Value="False"/>
    <Setter Property="Template"><Setter.Value><ControlTemplate TargetType="RepeatButton">
      <Border x:Name="Shape" CornerRadius="5" Margin="2" Background="Transparent"><ContentPresenter HorizontalAlignment="Center" VerticalAlignment="Center"/></Border>
      <ControlTemplate.Triggers><Trigger Property="IsMouseOver" Value="True"><Setter TargetName="Shape" Property="Background" Value="{DynamicResource Soft}"/></Trigger></ControlTemplate.Triggers>
    </ControlTemplate></Setter.Value></Setter>
  </Style>
  <Style x:Key="Number" TargetType="TextBox">
    <Setter Property="Foreground" Value="{DynamicResource Ink}"/>
    <Setter Property="CaretBrush" Value="{DynamicResource Ink}"/>
    <Setter Property="SelectionBrush" Value="{DynamicResource Accent}"/>
    <Setter Property="Background" Value="Transparent"/>
    <Setter Property="BorderThickness" Value="0"/>
    <Setter Property="TextAlignment" Value="Center"/>
    <Setter Property="VerticalContentAlignment" Value="Center"/>
    <Setter Property="MaxLength" Value="4"/>
  </Style>
  <Style x:Key="NumberFrame" TargetType="Border">
    <Setter Property="Width" Value="112"/>
    <Setter Property="Height" Value="28"/>
    <Setter Property="CornerRadius" Value="6"/>
    <Setter Property="BorderThickness" Value="1"/>
    <Setter Property="Background" Value="{DynamicResource Field}"/>
    <Setter Property="BorderBrush" Value="{DynamicResource Line}"/>
    <Style.Triggers>
      <Trigger Property="IsKeyboardFocusWithin" Value="True"><Setter Property="BorderBrush" Value="{DynamicResource Accent}"/></Trigger>
      <Trigger Property="IsEnabled" Value="False"><Setter Property="Opacity" Value="0.5"/></Trigger>
    </Style.Triggers>
  </Style>
  <Style TargetType="CheckBox">
    <Setter Property="Foreground" Value="{DynamicResource Ink}"/>
    <Setter Property="FocusVisualStyle" Value="{StaticResource Focus}"/>
    <Setter Property="Template"><Setter.Value><ControlTemplate TargetType="CheckBox">
      <Grid Background="Transparent">
        <Grid.ColumnDefinitions><ColumnDefinition Width="Auto"/><ColumnDefinition/></Grid.ColumnDefinitions>
        <Border x:Name="Box" Width="18" Height="18" CornerRadius="4" BorderThickness="1" BorderBrush="{DynamicResource Muted}" Background="{DynamicResource Field}">
          <Path x:Name="Mark" Data="M 3.5,8 L 6.7,11.2 L 12.5,4.8" Stroke="{DynamicResource AccentInk}" StrokeThickness="2" StrokeStartLineCap="Round" StrokeEndLineCap="Round" StrokeLineJoin="Round" Opacity="0"/>
        </Border>
        <ContentPresenter Grid.Column="1" Margin="9,0,0,0" VerticalAlignment="Center"/>
      </Grid>
      <ControlTemplate.Triggers>
        <Trigger Property="IsMouseOver" Value="True"><Setter TargetName="Box" Property="BorderBrush" Value="{DynamicResource Accent}"/></Trigger>
        <Trigger Property="IsChecked" Value="True">
          <Setter TargetName="Box" Property="Background" Value="{DynamicResource Accent}"/>
          <Setter TargetName="Box" Property="BorderBrush" Value="{DynamicResource Accent}"/>
          <Setter TargetName="Mark" Property="Opacity" Value="1"/>
        </Trigger>
        <Trigger Property="IsEnabled" Value="False"><Setter Property="Opacity" Value="0.5"/></Trigger>
      </ControlTemplate.Triggers>
    </ControlTemplate></Setter.Value></Setter>
  </Style>
  <Style TargetType="ProgressBar">
    <Setter Property="Height" Value="4"/>
    <Setter Property="Template"><Setter.Value><ControlTemplate TargetType="ProgressBar">
      <Grid ClipToBounds="True">
        <Border CornerRadius="2" Background="{DynamicResource Soft}"/>
        <Border CornerRadius="2" HorizontalAlignment="Left" Width="90" Background="{DynamicResource Accent}">
          <Border.RenderTransform><TranslateTransform x:Name="Move" X="-90"/></Border.RenderTransform>
        </Border>
      </Grid>
      <ControlTemplate.Triggers><Trigger Property="IsVisible" Value="True">
        <Trigger.EnterActions><BeginStoryboard x:Name="Run"><Storyboard RepeatBehavior="Forever">
          <DoubleAnimation Storyboard.TargetName="Move" Storyboard.TargetProperty="X" From="-90" To="200" Duration="0:0:1.6"/>
        </Storyboard></BeginStoryboard></Trigger.EnterActions>
        <Trigger.ExitActions><StopStoryboard BeginStoryboardName="Run"/></Trigger.ExitActions>
      </Trigger></ControlTemplate.Triggers>
    </ControlTemplate></Setter.Value></Setter>
  </Style>
</ResourceDictionary>
'@

# Jede Farbe gibt es als Pinsel (Page) und als Farbwert (PageColor)
$colors = '<ResourceDictionary xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation" xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml">' +
    (-join ($theme.Keys | ForEach-Object { "<SolidColorBrush x:Key=`"$_`" Color=`"$($theme[$_])`"/><Color x:Key=`"${_}Color`">$($theme[$_])</Color>" })) +
    '</ResourceDictionary>'

# WPF kann diese .ico nicht selbst lesen, daher über System.Drawing
$icon = New-Object Drawing.Icon (Join-Path $Pictures 'cosmo.ico'), 48, 48
$appIcon = [Windows.Interop.Imaging]::CreateBitmapSourceFromHIcon($icon.Handle, [Windows.Int32Rect]::Empty,
    [Windows.Media.Imaging.BitmapSizeOptions]::FromEmptyOptions())

function New-ThemedWindow([string]$xaml) {
    $w = [Windows.Markup.XamlReader]::Parse($xaml)
    $w.Resources.MergedDictionaries.Add([Windows.Markup.XamlReader]::Parse($styles))
    $w.Resources.MergedDictionaries.Add([Windows.Markup.XamlReader]::Parse($colors))
    $w.Icon = $appIcon
    # Titelleiste in den Farben des Fensters (Hintergrund und Schrift ab Windows 11)
    $handle = (New-Object Windows.Interop.WindowInteropHelper $w).EnsureHandle()
    $page = $w.FindResource('PageColor'); $ink = $w.FindResource('InkColor')
    $values = @{ 20 = [int]$isDark; 35 = $page.R + 256 * $page.G + 65536 * $page.B; 36 = $ink.R + 256 * $ink.G + 65536 * $ink.B }
    foreach ($attribute in $values.Keys) {
        $value = [int]$values[$attribute]
        [void][SimpleVm.Native]::DwmSetWindowAttribute($handle, $attribute, [ref]$value, 4)
    }
    return $w
}

# ---------------------------------------------------------------- Hauptfenster

$form = New-ThemedWindow @'
<Window xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation" xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml"
        Title="Simple VM by Cosmo" SizeToContent="WidthAndHeight" ResizeMode="CanMinimize" WindowStartupLocation="CenterScreen"
        FontFamily="Segoe UI" FontSize="13.5" UseLayoutRounding="True" SnapsToDevicePixels="True" TextOptions.TextFormattingMode="Display"
        Background="{DynamicResource Page}" Foreground="{DynamicResource Ink}">
  <StackPanel Width="316" Margin="12,8,12,7">
    <Border CornerRadius="9" Height="62">
      <Border.Background><LinearGradientBrush StartPoint="0,0" EndPoint="0,1">
        <GradientStop Color="{DynamicResource SkyTopColor}"/><GradientStop Color="{DynamicResource SkyBottomColor}" Offset="1"/>
      </LinearGradientBrush></Border.Background>
      <Grid Margin="8,0,8,0">
        <Grid.ColumnDefinitions><ColumnDefinition Width="46"/><ColumnDefinition/></Grid.ColumnDefinitions>
        <Image x:Name="Cosmo" Height="54" VerticalAlignment="Bottom" Margin="0,0,0,3" RenderOptions.BitmapScalingMode="HighQuality"/>
        <Path Grid.Column="1" Data="M 7,0 L 0,5 L 7,10 Z" Fill="{DynamicResource Card}" HorizontalAlignment="Left" VerticalAlignment="Center" Margin="2,0,0,0"/>
        <Border Grid.Column="1" Margin="8,0,0,0" CornerRadius="8" Background="{DynamicResource Card}" VerticalAlignment="Center" Padding="9,5" MinHeight="30">
          <TextBlock x:Name="Status" FontSize="12" TextWrapping="Wrap" VerticalAlignment="Center" AutomationProperties.LiveSetting="Polite"/>
        </Border>
      </Grid>
    </Border>
    <Border CornerRadius="9" Margin="0,8,0,0" Padding="12,8" Background="{DynamicResource Card}" BorderBrush="{DynamicResource Line}" BorderThickness="1">
      <StackPanel>
        <StackPanel x:Name="Numbers"/>
        <CheckBox x:Name="Desktop" Margin="0,5,0,1" Content="Mit Desktop (sieht aus wie ein PC)"/>
      </StackPanel>
    </Border>
    <Grid Margin="0,8,0,0" Height="34">
      <Button x:Name="Start" Style="{DynamicResource Primary}" Content="VM starten"/>
      <UniformGrid x:Name="Running" Columns="2">
        <Button x:Name="Terminal" Margin="0,0,4,0" Padding="4,0" Content="Terminal öffnen"/>
        <Button x:Name="Stop" Margin="4,0,0,0" Padding="4,0" Content="Beenden &amp; löschen"/>
      </UniformGrid>
    </Grid>
    <DockPanel Margin="0,7,0,0" Height="16">
      <Button x:Name="About" DockPanel.Dock="Right" Margin="12,0,0,0" Style="{DynamicResource Quiet}" Content="Made by SommerLab19" ToolTip="Über Simple VM"/>
      <ProgressBar x:Name="Bar" VerticalAlignment="Center"/>
    </DockPanel>
  </StackPanel>
</Window>
'@

$cosmo = $form.FindName('Cosmo');     $status = $form.FindName('Status');    $desktop = $form.FindName('Desktop')
$btnStart = $form.FindName('Start');  $running = $form.FindName('Running');  $btnTerm = $form.FindName('Terminal')
$btnStop = $form.FindName('Stop');    $btnAbout = $form.FindName('About');   $bar = $form.FindName('Bar')

function Set-Number($n, [int]$value) {
    $n.Value = [Math]::Max($n.Minimum, [Math]::Min($n.Maximum, $value))
    $n.Box.Text = "$($n.Value)"
}

function Read-Number($n) {
    # Getippten Wert übernehmen; Ungültiges wird durch den letzten gültigen Wert ersetzt
    $typed = 0
    if ([int]::TryParse($n.Box.Text, [ref]$typed)) { Set-Number $n $typed } else { Set-Number $n $n.Value }
}

function Step-Number($n, [int]$by) {
    Read-Number $n
    Set-Number $n ($n.Value + $by)
}

function Add-Number([string]$label, [int]$min, [int]$max, [int]$value) {
    $row = [Windows.Markup.XamlReader]::Parse(@"
<DockPanel xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation" xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml" Margin="0,0,0,4">
  <Border x:Name="Frame" DockPanel.Dock="Right" Style="{DynamicResource NumberFrame}"><DockPanel>
    <RepeatButton x:Name="Less" DockPanel.Dock="Left" Style="{DynamicResource Step}" Content="−" AutomationProperties.Name="$label verringern"/>
    <RepeatButton x:Name="More" DockPanel.Dock="Right" Style="{DynamicResource Step}" Content="+" AutomationProperties.Name="$label erhöhen"/>
    <TextBox x:Name="Box" Style="{DynamicResource Number}" AutomationProperties.Name="$label"/>
  </DockPanel></Border>
  <TextBlock Text="$label" VerticalAlignment="Center" Foreground="{DynamicResource Muted}"/>
</DockPanel>
"@)
    $n = [pscustomobject]@{ Minimum = $min; Maximum = [Math]::Max($min, $max); Value = $value
                            Box = $row.FindName('Box'); Frame = $row.FindName('Frame') }
    foreach ($c in $n.Box, $row.FindName('Less'), $row.FindName('More')) { $c.Tag = $n }
    $n.Box.Add_LostKeyboardFocus({ Read-Number $this.Tag })
    $n.Box.Add_PreviewKeyDown({
        if ($_.Key -eq 'Up')   { Step-Number $this.Tag 1;  $_.Handled = $true }
        if ($_.Key -eq 'Down') { Step-Number $this.Tag -1; $_.Handled = $true }
    })
    $row.FindName('Less').Add_Click({ Step-Number $this.Tag -1 })
    $row.FindName('More').Add_Click({ Step-Number $this.Tag 1 })
    [void]$form.FindName('Numbers').Children.Add($row)
    Set-Number $n $value
    return $n
}

$hostGb = [Math]::Floor((Get-CimInstance Win32_ComputerSystem).TotalPhysicalMemory / 1GB)
$ram    = Add-Number 'RAM (GB)'        1 ([Math]::Min(64, $hostGb - 2)) 2
$cpu    = Add-Number 'CPU-Kerne'       1 ([Math]::Min(64, [Environment]::ProcessorCount)) 2
$disk   = Add-Number 'Festplatte (GB)' 8 1000 10

$updateDesktop = {
    # Desktop braucht mehr Platz: Mindestwerte anheben und sinnvolle Werte vorschlagen
    if ($desktop.IsChecked) {
        $ram.Minimum = [Math]::Min(2, $ram.Maximum); $disk.Minimum = 10
        if ($ram.Value -lt 4)   { Set-Number $ram 4 }
        if ($disk.Value -lt 20) { Set-Number $disk 20 }
    } else { $ram.Minimum = 1; $disk.Minimum = 8 }
}
$desktop.Add_Checked($updateDesktop)
$desktop.Add_Unchecked($updateDesktop)

$poses = @{}
function Show-Cosmo([string]$pose, [string]$text) {
    if (-not $poses[$pose]) { $poses[$pose] = New-Object Windows.Media.Imaging.BitmapImage ([Uri](Join-Path $Pictures "cosmo-$pose.png")) }
    if ($cosmo.Source -ne $poses[$pose]) { $cosmo.Source = $poses[$pose] }
    if ($status.Text -ne $text) { $status.Text = $text }
}

function Show-State([string]$pose, [string]$text) {
    $isRunning = $null -ne $script:vm
    $ready     = $isRunning -and $script:vm.Ready
    Show-Cosmo $pose $text
    $btnStart.Visibility = if ($isRunning) { 'Hidden' } else { 'Visible' }
    $running.Visibility  = if ($isRunning) { 'Visible' } else { 'Hidden' }
    $bar.Visibility      = if ($isRunning -and -not $ready) { 'Visible' } else { 'Hidden' }
    $btnTerm.IsEnabled   = $ready
    foreach ($n in $ram, $cpu, $disk) { $n.Frame.IsEnabled = -not $isRunning }
    $desktop.IsEnabled   = -not $isRunning
}

# ---------------------------------------------------------------- Dialoge

function Show-Dialog([string]$title, [string]$text, [string]$yes, [string]$no, [string]$pose) {
    # Gibt $true zurück, wenn die hervorgehobene Schaltfläche gewählt wurde. Ohne $no gibt es nur diese eine.
    $d = New-ThemedWindow @'
<Window xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation" xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml"
        SizeToContent="WidthAndHeight" ResizeMode="NoResize" ShowInTaskbar="False" WindowStartupLocation="CenterOwner"
        FontFamily="Segoe UI" FontSize="13" UseLayoutRounding="True" TextOptions.TextFormattingMode="Display"
        Background="{DynamicResource Page}" Foreground="{DynamicResource Ink}">
  <StackPanel Width="380" Margin="16,12,16,14">
    <DockPanel>
      <Image x:Name="Picture" DockPanel.Dock="Left" Height="76" VerticalAlignment="Top" Margin="0,0,14,0" RenderOptions.BitmapScalingMode="HighQuality"/>
      <ScrollViewer MaxHeight="320" VerticalScrollBarVisibility="Auto"><TextBlock x:Name="Message" TextWrapping="Wrap"/></ScrollViewer>
    </DockPanel>
    <StackPanel Orientation="Horizontal" HorizontalAlignment="Right" Margin="0,14,0,0">
      <Button x:Name="Yes" Style="{DynamicResource Primary}" IsDefault="True"/>
      <Button x:Name="No" Margin="8,0,0,0" IsCancel="True"/>
    </StackPanel>
  </StackPanel>
</Window>
'@
    $d.Title = $title; $d.Owner = $form
    $d.FindName('Message').Text = $text
    $d.FindName('Picture').Source = New-Object Windows.Media.Imaging.BitmapImage ([Uri](Join-Path $Pictures "cosmo-$pose.png"))
    $d.FindName('Yes').Content = $yes
    $d.FindName('Yes').Add_Click({ [Windows.Window]::GetWindow($this).DialogResult = $true })
    if ($no) { $d.FindName('No').Content = $no } else { $d.FindName('No').Visibility = 'Collapsed'; $d.FindName('Yes').IsCancel = $true }
    return [bool]$d.ShowDialog()
}

function Show-About {
    $text = "Version $Version`nMade by SommerLab19`n`n" +
        "Kostenlos und quelloffen unter der MIT-Lizenz, ohne Gewähr. Die VMs laufen nur auf deinem PC. " +
        "Aus dem Internet lädt das Programm nur Ubuntu und dessen Pakete.`n`n" +
        "Simple VM startet die VMs mit QEMU (GPL, getrennt installiert).`n`n" +
        "Cosmo ist das Maskottchen des Projekts, seine Bilder sind mit Unterstützung von KI entstanden.`n`n" +
        "Quellcode, Hilfe und Fehler melden:`n$WebPage"
    if (Show-Dialog 'Über Simple VM' $text 'Webseite öffnen' 'Schließen' 'wave') { Start-Process $WebPage }
}

# ---------------------------------------------------------------- VM steuern

function Get-FreePort {
    $l = New-Object Net.Sockets.TcpListener([Net.IPAddress]::Loopback, 0)
    $l.Start(); $port = $l.LocalEndpoint.Port; $l.Stop()
    return $port
}

# Umgeleitete Ausgaben von PowerShell 5.1 sind in der OEM-Codepage (sonst falsche Umlaute)
$oem = [Text.Encoding]::GetEncoding((Get-Culture).TextInfo.OEMCodePage)

function Read-Shared([string]$path) {
    # Die Datei ist noch zum Schreiben geöffnet, daher ausdrücklich geteilt lesen
    if (-not (Test-Path $path)) { return '' }
    $fs = [IO.File]::Open($path, 'Open', 'Read', 'ReadWrite')
    try { return (New-Object IO.StreamReader($fs, $oem)).ReadToEnd() } finally { $fs.Dispose() }
}

function Start-Vm {
    foreach ($n in $ram, $cpu, $disk) { Read-Number $n }
    $name = 'vm-' + (Get-Date -Format 'yyyyMMdd-HHmmss') + '-' + [guid]::NewGuid().ToString('N').Substring(0, 4)
    $port = Get-FreePort
    $log  = Join-Path $env:TEMP "simplevm-$name.log"
    $argLine = "-NoProfile -ExecutionPolicy Bypass -File `"$Script`" -Name $name -SshPort $port " +
               "-Memory $($ram.Value * 1024) -Cpus $($cpu.Value) -DiskGB $($disk.Value) -ConsoleLog `"$log.console`" " +
               $(if ($desktop.IsChecked) { '-Desktop' } else { '-Headless' })
    $p = Start-Process powershell.exe -ArgumentList $argLine -WindowStyle Hidden -PassThru `
        -RedirectStandardOutput $log -RedirectStandardError "$log.err"
    $script:vm = @{ Name = $name; Port = $port; Process = $p; Log = $log; Ready = $false
                    Desktop = [bool]$desktop.IsChecked; Started = Get-Date }
    Show-State 'focus' 'Ich bereite alles vor ...'
    $timer.Start()
}

function Open-Terminal {
    $key = Join-Path (Join-Path $Root $script:vm.Name) 'id_ed25519'
    Start-Process ssh.exe -ArgumentList ("-i `"$key`" -p $($script:vm.Port) -o StrictHostKeyChecking=no " +
        '-o UserKnownHostsFile=NUL -o LogLevel=ERROR tester@127.0.0.1')
}

function Close-Vm([string]$pose, [string]$message) {
    # Hartes Beenden ist hier in Ordnung: Die Disk wird ohnehin gelöscht.
    $timer.Stop()
    $v = $script:vm
    if (-not $v.Process.HasExited) {
        Start-Process taskkill.exe -ArgumentList "/T /F /PID $($v.Process.Id)" -WindowStyle Hidden -Wait
        [void]$v.Process.WaitForExit(5000)
    }
    $dir = Join-Path $Root $v.Name
    for ($i = 0; $i -lt 10 -and (Test-Path $dir); $i++) {
        Remove-Item $dir -Recurse -Force -ErrorAction SilentlyContinue
        if (Test-Path $dir) { Start-Sleep -Milliseconds 300 }
    }
    if (Test-Path $dir) { $pose = 'comfort'; $message = "VM beendet, aber der Ordner $($v.Name) ließ sich nicht löschen." }
    Remove-Item $v.Log, "$($v.Log).err", "$($v.Log).console" -Force -ErrorAction SilentlyContinue
    $script:vm = $null
    Show-State $pose $message
}

$goodbye = 'VM beendet und gelöscht. Bis zum nächsten Mal!'
$timer = New-Object Windows.Threading.DispatcherTimer -Property @{ Interval = [TimeSpan]::FromMilliseconds(700) }
$timer.Add_Tick({
    if ($script:vm.Process.HasExited) {
        if ($script:vm.Ready) { Close-Vm 'rest' $goodbye; return }
        $timer.Stop()
        $details = ((Read-Shared "$($script:vm.Log).err") + "`n" +
                    (((Read-Shared $script:vm.Log) -split "`n" | Select-Object -Last 8) -join "`n")).Trim()
        Close-Vm 'comfort' 'Das hat leider nicht geklappt.'
        [void](Show-Dialog 'Start fehlgeschlagen' $details 'Schließen' '' 'comfort')
        return
    }
    if ($script:vm.Ready) { return }
    $text = Read-Shared $script:vm.Log
    $slow = $text -match 'Beschleunigung: tcg'
    if ((Read-Shared "$($script:vm.Log).console") -match 'SIMPLEVM-READY') {
        $script:vm.Ready = $true
        Show-State 'happy' $(if ($slow) { 'Die VM läuft, aber langsam: Hardwarebeschleunigung fehlt.' } else { 'Die VM läuft. Viel Spaß!' })
        if (-not $script:vm.Desktop) { Open-Terminal }
    }
    elseif ($text -match 'SSH: ')          { Show-Cosmo 'focus' 'Linux startet ...' }
    elseif ($text -match 'Richte Desktop ein') {
        $min = [int][Math]::Floor(((Get-Date) - $script:vm.Started).TotalMinutes)
        $time = if ($slow) { 'ohne Beschleunigung sehr lange' } else { 'einige Minuten' }
        Show-Cosmo 'progress' "Ich richte einmalig den Desktop ein. Das dauert $time (bisher $min min)."
    }
    elseif ($text -match 'Lade Ubuntu')    { Show-Cosmo 'progress' 'Ich lade Ubuntu (einmalig, ca. 600 MB) ...' }
})

$btnStart.Add_Click({
    try { Start-Vm }
    catch { [void](Show-Dialog 'Fehler' "$_" 'Schließen' '' 'comfort') }
})
$btnTerm.Add_Click({ Open-Terminal })
$btnStop.Add_Click({ Close-Vm 'rest' $goodbye })
$btnAbout.Add_Click({ Show-About })
$form.Add_Closing({
    if ($null -eq $script:vm) { return }
    if (-not (Show-Dialog 'Simple VM' 'Die VM wird beendet und gelöscht. Fortfahren?' 'Beenden & löschen' 'Abbrechen' 'focus')) { $_.Cancel = $true }
    elseif ($null -ne $script:vm) { Close-Vm 'rest' $goodbye }
})

Show-State 'wave' 'Hallo, ich bin Cosmo! Welche VM darf es sein?'
[void]$form.ShowDialog()
