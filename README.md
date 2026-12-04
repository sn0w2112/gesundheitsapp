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

Seit Schritt 4 vergleicht die Ruhepuls-Kachel mit dem Mittel der 30 Vortage (ersatzweise 7 Tage, solange Daten fehlen).

## Stand: Schritt 2 – Garmin-Anbindung

Über **Garmin verbinden** (Symbolleiste) wird der persönliche API-Key der
[Garmin Connect Personal API](https://developer.garmin.com/gc-developer-program/personal/personal-faq/) eingetragen.
Der Key liegt nur im Schlüsselbund des Macs. Die App tauscht ihn bei Garmin gegen ein Zugriffstoken (24 h gültig,
nur im Arbeitsspeicher) und ruft damit die Daten ab. Ohne Key zeigt das Dashboard weiter Testdaten.

| Kachel | Garmin-Endpunkt |
|---|---|
| Schlaf | `sleep-service/sleep/dailySleepSummariesByDate` (fehlende Tage einzeln über `dailySleep`) |
| HRV-Status | `hrv-service/hrv/daily` |
| Ruhepuls | `usersummary-service/v2/dailysummaries`, ergänzt aus Schlaf und `dailyHeartRate` |
| Schritte | `usersummary-service/stats/steps/daily` |
| Gewicht | `weight-service/weight/range` (manuell in Garmin Connect erfasst) |
| Trinkmenge | `usersummary-service/stats/hydration/daily` (auf der Uhr erfasst) |
| Rollentrainer | `activitylist-service/activities/search/activities` (Typ `indoor_cycling`/`virtual_ride`) |
| Trainingsbereitschaft, Belastungsfokus | liefert die Personal API nicht → eigene Berechnung (Schritt 4) |

Garmin veröffentlicht nur die Pfade, nicht die Antwortformate. Die Auswertung liest deshalb tolerant
(`GarminMapping`). Bleibt eine Kachel leer, speichert *Garmin verbinden → Rohdaten lokal speichern* die
Antworten der letzten 3 Tage in `~/Library/Containers/local.gesundheitsapp/Data/Library/Application Support/Garmin-Rohdaten/`,
damit sich die Feldnamen anpassen lassen.

Hinweis: Weil die App lokal ohne Developer-Account signiert wird, fragt macOS nach einem neuen Build eventuell,
ob die App auf den Schlüsselbund-Eintrag zugreifen darf. „Immer erlauben“ wählen.

## Stand: Schritt 3 – Journal

Reiter **Journal** neben **Heute**. Jede Eingabe wird sofort lokal (SwiftData) gespeichert, ältere Tage sind über die Pfeile nachtragbar.

| Zeitpunkt | Frage | Grundlage |
|---|---|---|
| Morgens | Hooper-Index: Müdigkeit, Muskelkater, Stress, Schlafqualität je 1–7 (Summe 4–28) | Hooper & Mackinnon 1995 |
| Abends | Krankheitszeichen: gesund / nur über dem Hals / unter dem Hals oder Fieber | Neck-Check (Eichner 1993) |
| Abends | Alkohol in Standardgetränken (0–8) | |
| Nach jeder Einheit | Session-RPE 1–10 je Garmin-Aktivität, Last = RPE × min | Foster et al. 2001 |
| Optional (Symbolleiste) | Spätes Essen, Koffein nach 14 Uhr, Bildschirm im Bett | |

Auswertung im Kernpaket (`Packages/HealthCore/Sources/HealthCore/Journal/`), vorbereitet für die Ampel in Schritt 4:
- Hooper auffällig, wenn die Summe ≥ eigenes Mittel + 1 SD der letzten 28 Tage (ab 7 Einträgen) oder ein Item ≥ 6.
- Krankheit unter dem Hals → `blocksTraining` (Ampel Rot).
- Tageslast aus Session-RPE (`JournalEvaluation.dailyLoad`) für Fitness/Ermüdung.

## Stand: Schritt 4 – Tagesampel und Belastung

Drei neue Kacheln, jede mit **ⓘ** für die Begründung (einzelne Prüfungen, Messwerte, Quellen, Hinweise).
Logik in `Packages/HealthCore/Sources/HealthCore/Steering/`. Das Dashboard lädt dafür 90 Tage Garmin-Verlauf
(in Abschnitten zu 28 Tagen); Journal und Session-RPE kommen aus der lokalen Datenbank.

**Tagesampel** (`DailyReadiness`) – sechs Prüfungen am Morgen:

| Signal | Gelb, wenn … | Rot, wenn … | Quelle |
|---|---|---|---|
| Krankheit (jüngster Abend-Check) | nur über dem Hals | unter dem Hals / Fieber | Neck-Check, Eichner 1993 |
| HRV-Trend | 7-Tage-Mittel ln(RMSSD) unter Normalband (60 Tage, Mittel − 0,5 SD) | unter dem Band **und** Ruhepuls ≥ +5 | Plews et al. 2013; Kiviniemi et al. 2007 |
| Ruhepuls | ≥ 5 /min über dem Mittel der 30 Vortage | (siehe HRV) | Plews et al. 2013, Schwelle Praxiswert |
| Schlaf | letzte Nacht < 6 h oder Ø 3 Nächte < 7 h | – | Watson et al. 2015 |
| Hooper-Index | Summe ≥ eigenes Mittel + 1 SD oder ein Item ≥ 6 | – | Hooper & Mackinnon 1995; Saw et al. 2016 |
| Form | Ermüdung > 30 % über Fitness | – | Banister 1975 / TrainingPeaks PMC, Schwelle Praxiswert |

Ergebnis: 0 gelbe Signale = **Grün** (Intensität erlaubt), 1 = **Gelb-Grün** (keine Intensität), ≥ 2 = **Gelb**
(nur locker ≤ 45 min), Rot = Ruhetag. Alkohol am Vorabend wird als Erklärung genannt, ändert die Ampel aber nicht
(Pietilä et al. 2018). Garmins Trainingsbereitschaft erscheint nur zum Vergleich.

Anlaufphase: Das HRV-Band braucht 28 Nächte in 60 Tagen, die Ruhepuls-Basis 14 Tage, die Form 28 Tage seit der
ersten bewerteten Einheit. Bis dahin ist die Prüfung grau („im Aufbau“) und zählt nicht.

**Belastung (Form)** (`TrainingLoad`): Tageslast = Σ Session-RPE × min (Foster et al. 2001).
Fitness = 42-Tage-, Ermüdung = 7-Tage-Mittel (`neu = alt + (Last − alt) / Tage`), Form = Fitness − Ermüdung,
Stand Vorabend. Kein Acute:Chronic-Verhältnis als Regel (Impellizzeri et al. 2020).
Einheiten ohne RPE fehlen in der Last; die App weist darauf hin.

**Belastungsfokus (4 Wochen)** (`IntensityDistribution`): Ausdauerminuten nach Session-RPE in locker (1–4),
mittel (5–6), hart (7–10) (Seiler & Kjerland 2006). Ziel ≥ 75 % locker (Seiler 2010). Bewertet ab 3 Einheiten.

## Stand: Schritt 5 – Ziele

Beim ersten Start fragt die App die Ziele ab (vorbelegt mit dem Planungsstand), danach jederzeit im Reiter **Ziele** änderbar.
Die Zielwerte des Dashboards kommen jetzt aus diesen Zielen; abgeschaltete Gewohnheiten verschwinden vom Dashboard.

| Ebene | Inhalt |
|---|---|
| 1 Gewicht | Start, Ziel, optional Zieltermin → nötiges Tempo, geprüft gegen 0,5–1 % KG/Woche (Helms et al. 2014) |
| 2 Pflicht-Gewohnheiten | Schlaf Ø, Schritte Ø, Rollentrainer/Woche, Trinkmenge, Kein Saft – je an/aus |
| 3 optional | Leistungsziel (FTP, 5 km, eigenes → 1 Qualitätseinheit/Woche) oder Event (→ Wettkampfmodus); sonst Gesundheitsmodus |
| Probier-Ziele | Wenn-dann-Pläne mit Probezeit, abends im Journal abhaken (Quote unter Ziele), danach behalten/anpassen/beenden (Swann et al. 2023, 2025; Gollwitzer & Sheeran 2006) |

Logik in `Packages/HealthCore/Sources/HealthCore/Goals/`, gespeichert als ein SwiftData-Datensatz `GoalsRecord` (JSON).

## Stand: Schritt 6 – Ernährung

Reiter **Ernährung**: Einträge je Mahlzeit (Frühstück, Mittag, Abend, Snacks), sofort lokal gespeichert (SwiftData `FoodLogEntry`).
Erfassen über **Favoriten** (ein Klick trägt die letzte Menge ein), **Grundlebensmittel (BLS)**, **Markenprodukt**
(Open Food Facts, Name oder Barcode) oder **eigene Angabe** von der Packung. Rezepte (Mittag/Abend) folgen mit Schritt 7.

| Teil | Regel | Quelle |
|---|---|---|
| Verbrauch, Start | Grundumsatz Mifflin-St Jeor × PAL (DGE-Stufen) | Mifflin et al. 1990; Frankenfield et al. 2005 |
| Verbrauch, adaptiv | ab 14 vollständig erfassten Tagen und 8 Wiegungen in 4 Wochen: Ø gegessen − Gewichtstrend × 7.700 kcal/kg, auf ±30 % der Formel begrenzt | Hall 2008 |
| Defizit | Tempo aus den Zielen, begrenzt auf 0,5–1 % KG/Woche; nie unter Grundumsatz | Helms et al. 2014 |
| Eiweiß | 1,6 g/kg × 7-Tage-Gewicht (einstellbar) | Morton et al. 2018 |
| Bewertung | kcal ±10 % um das Ziel, Eiweiß ≥ 90 %; Kachel zeigt heute „bisher“ und Treffer der letzten 7 Tage | Burke et al. 2011 |

Logik in `Packages/HealthCore/Sources/HealthCore/Nutrition/`. Körperdaten liegen in den Zielen (`GoalSettings.nutrition`).

Nährwertquellen: Bundeslebensmittelschlüssel 4.0, Max Rubner-Institut (2025), CC BY 4.0, DOI 10.25826/Data20251217-134202-0
(Auszug als `Gesundheitsapp/Resources/bls40.csv`, erzeugt mit `Scripts/bls_to_csv.py`); Open Food Facts (ODbL).

## Aufbau

```
Gesundheitsapp.xcodeproj      Xcode-Projekt (öffnen!)
Gesundheitsapp/               SwiftUI-App (Ansichten, SwiftData)
Packages/HealthCore/          Logik ohne UI: Modelle, Berechnungen, Datenquellen + Unit-Tests
```

Das Dashboard kennt nur das Protokoll `HealthDataSource`. Dahinter steckt `GarminDataSource`
(`Packages/HealthCore/Sources/HealthCore/Garmin/`) oder `TestDataSource`. Die Auswahl trifft `DataSourceFactory`.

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

## Stand: Schritt 7 – Rezeptimport, Wochenplan, Einkaufsliste

Reiter **Küche** mit Wochenplan, Einkaufsliste, Rezepten und Vorlieben. Rezepte und Wochenpläne erstellt Claude im Chat
als JSON-Importdatei; die App kopiert dafür fertige Anfragen in die Zwischenablage und liest die Antwort wieder ein.
Anleitung und Format: [Docs/Rezeptimport.md](Docs/Rezeptimport.md).

| Teil | Regel | Grundlage |
|---|---|---|
| Tagesbilanz im Plan | Mittag + Abend + Ø Frühstück/Snacks gegen Tagesziel, ±10 % kcal, Eiweiß ≥ 90 % | Eiweiß ≈ 1,6 g/kg (Morton et al. 2018) |
| Portionen | je Mahlzeit wählbar, Standard aus den Vorlieben (mittags nur ich, abends Haushalt) | Entscheidung 04.12.2026 |
| Nährwerte | BLS 4.0 über Zutaten, Lücken aus Claudes Schätzung | |
