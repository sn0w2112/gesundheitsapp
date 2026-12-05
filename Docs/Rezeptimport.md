# Rezeptimport, Wochenplan und Einkaufsliste

Die App hat keinen Zugang zu Claude. Rezepte und Wochenpläne entstehen im normalen Claude-Chat als **Importdatei (JSON)**,
die App liest sie ein. Formale Beschreibung: [`import-schema-v1.json`](import-schema-v1.json) (JSON Schema, Draft 2020-12).

## Ablauf

### Rezept aus Bild oder Link
1. Reiter **Küche → Text für Claude → Rezept umwandeln (Bild/Link)**. Die App kopiert eine fertige Anfrage
   (mit Format, Beispiel, deinen Allergien und den schon vorhandenen Kurznamen).
2. Im Claude-Chat einfügen, Foto oder Link anhängen, senden.
3. Claudes Antwort kopieren (der ganze Text reicht, die App sucht sich das JSON heraus).
4. **Importieren → Aus Zwischenablage**. Die App zeigt neue/aktualisierte Rezepte und Hinweise, dann **Übernehmen**.

### Wochenplan
1. Zuerst einmal **Küche → Vorlieben** ausfüllen und speichern.
2. **Text für Claude → Wochenplan anfragen**. Die Anfrage enthält: Planwoche (nächster Montag bis Sonntag), Tagesziel
   kcal und Eiweiß aus dem Reiter Ernährung, Frühstück/Snacks, daraus das Budget für Mittag + Abend, Haushalt, Kochzeit,
   Vorlieben und vorhandene Rezepte.
3. In den Chat einfügen, Antwort wie oben importieren. Ein neuer Plan für dieselbe Woche ersetzt den alten.
4. **Wochenplan**: Portionen je Mahlzeit mit +/− anpassen. Jeder Tag zeigt die Bilanz gegen das Tagesziel.
5. **Einkaufsliste**: entsteht automatisch, gleiche Zutaten zusammengefasst, nach Abteilungen. Abhaken, „Offene kopieren“.

Ohne Körperdaten im Reiter Ernährung gibt es kein Tagesziel; dann ist „Wochenplan anfragen“ ausgegraut.

## Zielwerte und Belege

| Wert | Regel | Quelle |
|---|---|---|
| Energie | Tagesziel ±10 % | Tagesziel aus Schritt 6 (Mifflin-St Jeor × PAL, später adaptiv; Defizit nach Helms et al. 2014) |
| Eiweiß | mind. 90 % des Ziels ≈ 1,6 g/kg/Tag | Morton et al. 2018, Br J Sports Med 52:376–384 |
| Budget Mittag + Abend | Tagesziel − Frühstück/Snacks | Frühstück/Snacks: Ø Tagebuch der letzten 14 Tage ab 7 erfassten Tagen, vorher Startwert aus den Vorlieben |

Nährwerte der Rezepte: aus dem Bundeslebensmittelschlüssel (BLS 4.0), wenn alle Zutaten zugeordnet werden
(BLS-Code aus der Datei hat Vorrang, sonst Name). Fehlt eine Zutat, ergänzt die App den fehlenden Gewichtsanteil
aus Claudes Schätzung (`perServing`); ganz ohne Treffer gilt nur die Schätzung. Die Rezeptansicht zeigt, welche Basis gilt.

## Format, Version 1

```json
{
  "format": "gesundheitsapp-import",
  "version": 1,
  "recipes": [ … ],
  "weekPlan": { … }
}
```
Mindestens eins von `recipes` oder `weekPlan`.

### Rezept

| Feld | Pflicht | Bedeutung |
|---|---|---|
| `key` | – | Kurzname (klein, Bindestriche). Fehlt er, wird er aus dem Titel gebildet. Gleicher Kurzname = Rezept wird aktualisiert (behält seine ID). |
| `title` | ✓ | Titel |
| `servings` | ✓ | Portionen, für die die Mengen gelten (≥ 1) |
| `portionWeightG` | – | Gewicht einer fertigen Portion in g. Fehlt es: Rohgewicht ÷ Portionen |
| `meals` | – | `["lunch"]`, `["dinner"]` oder beide (Standard: beide) |
| `prepMinutes`, `tags`, `steps`, `sourceUrl`, `notes` | – | Zubereitungszeit, Schlagworte, Schritte, Quelle, Hinweise |
| `ingredients` | ✓ | Zutaten (siehe unten) |
| `perServing` | – | Claudes Schätzung je Portion: `kcal`, `proteinG` (Pflicht), `carbsG`, `fatG`, `fiberG` |

### Zutat

| Feld | Pflicht | Bedeutung |
|---|---|---|
| `name` | ✓ | Name, möglichst wie im Supermarkt („Rote Linsen“) |
| `grams` | ✓* | Gewicht in g (ml ≈ g). *Darf fehlen, wenn `unit` g, kg, ml oder l ist |
| `amount`, `unit` | – | Menge wie im Rezept, z. B. 2 „Stück“. Für die Einkaufsliste |
| `blsCode` | – | BLS-Code, nur wenn sicher |
| `category` | – | `produce`, `bakery`, `dairy`, `meatFish`, `dry`, `canned`, `frozen`, `spices`, `drinks`, `other` |
| `optional` | – | `true`: zählt nicht für Nährwerte und Einkaufsliste |
| `pantry` | – | `true`: Vorrat (Salz, Öl, Gewürze), steht unter „Vorrat prüfen“ |

### Wochenplan

| Feld | Pflicht | Bedeutung |
|---|---|---|
| `startDate` | ✓ | Montag der Planwoche, `JJJJ-MM-TT` |
| `meals[].date` | ✓ | Tag, `JJJJ-MM-TT` |
| `meals[].slot` | ✓ | `lunch` oder `dinner` |
| `meals[].recipe` | ✓ | Kurzname eines Rezepts aus der Datei oder aus der App |
| `meals[].portions` | – | Gekochte Portionen. Fehlt: Standard aus den Vorlieben (mittags nur ich / abends Haushalt o. ä.) |
| `meals[].myPortionG` | – | Sebastians Portion in g. Fehlt: eine Portion laut Rezept |
| `meals[].note` | – | Hinweis, z. B. „am Vorabend vorbereiten“ |

## Vorlage zum Abtippen (falls die App gerade nicht offen ist)

> Bitte wandle das angehängte Rezept in eine Importdatei für meine Gesundheitsapp um (Format
> „gesundheitsapp-import“, Version 1, siehe Beispiel). Jede Zutat mit Gramm, `portionWeightG` und
> `perServing` schätzen. Antworte nur mit dem JSON in einem Codeblock.

Die Texte aus der App sind vollständiger (Beispiel, Vorlieben, Zielwerte) und daher vorzuziehen.

## Fehler beim Import

Die App nennt alle Probleme auf einmal (z. B. „Zutat „Ei“ braucht „grams““). **Fehler kopieren**, in den Chat einfügen
und um eine korrigierte Datei bitten.
