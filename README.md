# Simple VM by Cosmo

Startet unter Windows mit einem Klick eine kleine Linux-VM zum Ausprobieren und Wegwerfen. RAM, CPU und Festplatte wählen, fertig. Beim Beenden wird die VM gelöscht.

## Voraussetzungen

- Windows 10 oder 11 (64 Bit). Hyper-V und Windows Pro sind nicht nötig. Getestet ist bisher nur Windows 11 Pro.
- [QEMU für Windows](https://www.qemu.org/download/#windows), zum Beispiel mit `winget install --id SoftwareFreedomConservancy.QEMU -e`
- Für volle Geschwindigkeit: Virtualisierung im BIOS und die Windows-Hypervisor-Plattform. Ohne sie läuft die VM deutlich langsamer.

## Benutzen

`SimpleVM.cmd` doppelklicken, Werte wählen und auf „VM starten“ klicken.

- **Ohne Desktop** öffnet sich ein Terminal, in dem du schon angemeldet bist.
- **Mit Desktop** öffnet sich ein Fenster mit grafischer Oberfläche (Xubuntu, Firefox), Ton und gemeinsamer Zwischenablage für Text.

Beim ersten Start lädt das Programm Ubuntu (ca. 600 MB). Beim ersten Start mit Desktop richtet es einmalig eine Vorlage ein. Das dauert einige Minuten und belegt etwa 5 GB.

Der Benutzer heißt `tester` und braucht kein Passwort, auch nicht für `sudo`.

**Wichtig:** Alles in der VM ist weg, sobald du sie beendest oder ihr Fenster schließt.

## Sicherheit

- Der SSH-Zugang ist nur vom eigenen PC aus erreichbar und nutzt für jede VM einen neuen Schlüssel.
- Mit Desktop teilen sich Windows und die VM die Zwischenablage (nur Text), aber nur solange das VM-Fenster aktiv ist. Wechselst du in die VM, können Programme dort den zuletzt in Windows kopierten Text lesen. Inhalte, die ein Passwortmanager als vertraulich markiert, werden nicht übertragen. Für nicht vertrauenswürdige Software ist die VM ohne Desktop die bessere Wahl.
- Die VM hat Zugriff aufs Internet und auf dein Heimnetz, aber nicht auf das Mikrofon oder die Dateien auf deinem PC (außer auf Ordner, die du selbst im Netzwerk freigibst).

## Ohne Oberfläche

```powershell
.\New-DisposableVm.ps1 -Memory 4096 -Cpus 4 -DiskGB 20
.\New-DisposableVm.ps1 -Desktop -Memory 4096 -DiskGB 20
```

## Dateien

- `SimpleVM.cmd`: Starter für die Oberfläche
- `SimpleVM-Gui.ps1`: Oberfläche (WPF)
- `Sync-Clipboard.ps1`: gemeinsame Zwischenablage mit der Desktop-VM
- `New-DisposableVm.ps1`: lädt Ubuntu, baut die Desktop-Vorlage und startet QEMU
- `%LOCALAPPDATA%\DisposableVMs\cache`: geladenes Ubuntu und Desktop-Vorlage. Der Ordner kann gelöscht werden, dann wird beides neu erstellt.

## Lizenz

Der Code steht unter der [MIT-Lizenz](LICENSE). Cosmo ist das Maskottchen des Projekts. Die Bilder in `assets/cosmo` sind mit Unterstützung von KI entstanden und von der MIT-Lizenz ausgenommen: Sie dürfen unverändert zusammen mit Simple VM weitergegeben, aber nicht für andere Projekte verwendet werden.
