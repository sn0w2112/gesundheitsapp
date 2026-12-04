# Gesundheitsapp

Persönliche Gesundheits-App für macOS (später iPhone). Führt Garmin-Daten, Journal, Training und Ernährung zusammen.
Alle Daten bleiben lokal auf dem Gerät (SwiftData), es gibt keinen Server.

## Stand: Schritt 1 – Gerüst + Dashboard mit Testdaten

Das Dashboard zeigt zehn Kacheln mit reproduzierbaren Testdaten:

| Kachel | Bewertung |
|---|---|
| Schlaf | letzte Nacht, Ampel nach Ø 7 Tage gegen 7:30 h |
| HRV-Status | Garmin-Status, Wert letzte Nacht, Ø 7 Tage |
| Ruhepuls | gegen Basis der 7 Vortage (≥ +3 Achtung, ≥ +5 auffällig) |
| Schritte | heute, Ampel nach Ø 7 Tage gegen 8.000 |
| Rollentrainer | Einheiten Mo–So gegen 2 |
| Gewicht | 7-Tage-Schnitt, Veränderung zur Vorwoche, Korridor 0,5–1 %/Woche (Helms et al. 2014), Fortschritt 95 → 85 kg |
| Trinkmenge | heute gegen 2,5 l |
| Kein Saft | Tages-Haken (lokal gespeichert) |
| Trainingsbereitschaft | Garmin-Wert, nur zum Vergleich |
| Belastungsfokus | Garmin, Mangel/Überschuss je Kategorie |

Die Ruhepuls-Schwellen sind eine Faustregel, bis in Schritt 4 die eigene Ampel kommt.

## Aufbau

```
Gesundheitsapp.xcodeproj      Xcode-Projekt (öffnen!)
Gesundheitsapp/               SwiftUI-App (Ansichten, SwiftData)
Packages/HealthCore/          Logik ohne UI: Modelle, Berechnungen, Datenquellen + Unit-Tests
```

Das Dashboard kennt nur das Protokoll `HealthDataSource`. Heute steckt dahinter `TestDataSource`,
in Schritt 2 kommt eine Garmin-Quelle dazu. Getauscht wird an genau einer Stelle: `GesundheitsappApp.swift`.

## Auf dem Mac öffnen

1. **Xcode** aus dem Mac App Store installieren und einmal starten (Zusatzkomponenten installieren lassen).
2. Repository klonen. Im Terminal:
   ```
   cd ~/Developer
   git clone https://github.com/sn0w2112/gesundheitsapp.git
   open gesundheitsapp/Gesundheitsapp.xcodeproj
   ```
   Alternativ in Xcode: *Integrate → Clone…* und die Repository-Adresse einfügen (GitHub-Anmeldung nötig, weil privat).
3. Oben in der Leiste als Ziel **My Mac** wählen und **⌘R** drücken. Die App startet mit Testdaten.
4. **⌘U** führt alle Unit-Tests aus.

Ein Apple-Developer-Account ist dafür nicht nötig: Die App wird lokal signiert („Sign to Run Locally“).
Für das iPhone braucht es später eine (kostenlose) Apple-ID in Xcode.

## Tests ohne Xcode

Jeder Push wird auf GitHub automatisch gebaut und getestet (Reiter *Actions*):
Logik-Tests unter Linux, App-Build und Tests auf einem Mac-Runner.
