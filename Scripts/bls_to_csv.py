#!/usr/bin/env python3
"""Erzeugt aus der BLS-4.0-Excel-Datei die kompakte Tabelle, die die App mitliefert.

Aufruf:  python3 Scripts/bls_to_csv.py BLS_4_0_Daten_2025_DE.xlsx Gesundheitsapp/Resources/bls40.csv
Braucht: pip install openpyxl

Quelle: Max Rubner-Institut (2025): Bundeslebensmittelschlüssel (BLS), Version 4.0.
DOI 10.25826/Data20251217-134202-0, Lizenz CC BY 4.0. Werte je 100 g essbarer Anteil.
Laut Dokumentation: „-“ = unbekannt (nicht 0), „TR“ = Spur, „<LOQ“/„<LOD“ = unter Bestimmungs-/Nachweisgrenze.
Spuren und Werte unter der Grenze werden als 0 übernommen, unbekannt bleibt leer.
"""
import csv
import sys

import openpyxl

NUTRIENTS = ["ENERCC", "PROT625", "CHO", "FAT", "FIBT"]


def value(cell):
    if cell is None:
        return ""
    if isinstance(cell, (int, float)):
        return f"{float(cell):.2f}".rstrip("0").rstrip(".")
    text = str(cell).strip()
    if text in ("", "-"):
        return ""
    if text.upper() == "TR" or text.startswith("<"):
        return "0"
    try:
        return value(float(text.replace(",", ".")))
    except ValueError:
        return ""


def main(source, target):
    workbook = openpyxl.load_workbook(source, read_only=True, data_only=True)
    sheet = workbook.worksheets[0]
    rows = sheet.iter_rows(values_only=True)
    header = [str(h or "").strip() for h in next(rows)]
    code_col = next(i for i, h in enumerate(header) if h.lower().startswith("bls code") or h.lower() == "sbls")
    name_col = next(i for i, h in enumerate(header) if h.lower().startswith("lebensmittelbezeichnung"))
    cols = {}
    for code in NUTRIENTS:
        cols[code] = next(i for i, h in enumerate(header) if h.split(" ")[0] == code)
    count = 0
    with open(target, "w", newline="", encoding="utf-8") as out:
        writer = csv.writer(out, delimiter=";", lineterminator="\n")
        writer.writerow(["code", "name", "kcal", "protein", "carbs", "fat", "fiber"])
        for row in rows:
            code = str(row[code_col] or "").strip()
            name = str(row[name_col] or "").strip().replace(";", ",")
            if not code or not name:
                continue
            writer.writerow([code, name] + [value(row[cols[c]]) for c in NUTRIENTS])
            count += 1
    print(f"{count} Lebensmittel nach {target} geschrieben")


if __name__ == "__main__":
    if len(sys.argv) != 3:
        sys.exit(__doc__)
    main(sys.argv[1], sys.argv[2])
