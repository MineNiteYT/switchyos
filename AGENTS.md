# AGENTS.md

Projektregeln für dieses Repo (Switch Arch Distro, Codename offen).

## Harte Regeln
- Niemals auf Blockgeräte schreiben (`dd`, `mkfs`, `parted`, `wipefs`, `sgdisk` etc.). Nur Image-Dateien unter `dist/` oder explizit benannten Dateien bauen.
- Niemals eMMC/NAND der Switch anfassen.
- Keine proprietäre Firmware ins Repo committen. Firmware nur als lokal vom Nutzer beizusteuernde Datei oder als zur Laufzeit legal beziehbares Artefakt dokumentieren.
- Nichts erfinden: jede URL, jeder Commit, jede Config-Option wird geprüft. Ungeprüftes als `UNGEPRÜFT` markieren und nicht als Tatsache ausgeben.
- Als belegt gilt eine Fremddatei, wenn Release-URL, Tag und selbst berechnete SHA256 dokumentiert sind. Gibt der Anbieter eine Prüfsumme an, muss sie übereinstimmen.
- Offene Punkte, die erst ein Hardwaretest klären kann, blockieren den Build nicht, sondern werden als `UNGEPRÜFT` notiert.
- Eine Phase nach der anderen. Am Ende jeder Phase: kurzer Bericht, offene Risiken, manueller Testschritt, dann stoppen.

## Technischer Rahmen
- Zielgerät: Nintendo Switch V1 (Erista, Tegra X1 / ODNX02-A2, 4x Cortex-A57, ARMv8.0-A, 4 GB RAM shared)
- Boot: Hekate (L4T) von SD-Karte
- Kernel: linux-nx 7.x (l4t-community), nicht L4T 4.9
- Userspace: Arch Linux ARM aarch64. Keine ARMv8.1+/LSE-Annahmen ohne Verifikation auf A57.
- Build-Host: x86_64 (CachyOS)
- Desktop (Vorschlag): KDE Plasma

## Arbeitsweise
- Vor destruktiven/irreversiblen Aktionen stoppen und nachfragen.
- Änderungen klein und nachvollziehbar halten.
- Quellen in `docs/` ablegen; Build-Skripte sollen prüfbar und idempotent sein.
