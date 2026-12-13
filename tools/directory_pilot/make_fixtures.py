"""Create only fictional institution records. Does not read the application."""
import hashlib
import json
from pathlib import Path

ROOT = Path(__file__).resolve().parent

def fixtures():
    cases, key = [], {}
    for i, town in enumerate(("Alder", "Birch", "Clover", "Dune", "Elm",
                             "Fern", "Grove", "Hazel", "Iris", "Juniper"), 1):
        for tier in ("E", "F", "U"):
            cid = hashlib.sha256(f"directory-pilot-{tier}-{i}".encode()).hexdigest()[:10]
            old = dict(name=f"{town} Vale Blood Centre", locality=f"{town} Vale",
                       address=f"{i} Sample Street", facility_code=f"FX-{cid}")
            def candidate(suffix, **delta):
                row = old | delta
                return dict(id=suffix, **row, source_url=f"https://registry.example/{cid.lower()}/{suffix}",
                            evidence_date="2026-12-01",
                            evidence=f"Fictional listing: {row['name']} | {row['locality']} | "
                                     f"{row['address']} | code: {row['facility_code'] or 'not published'}.")
            if tier == "E":  # exact identity, not necessarily same address
                address = old["address"] if i % 2 == 0 else f"{i+20} Sample Lane"
                rows = [candidate("a", address=address),
                        candidate("b", address="99 Wrong Lane", facility_code="OTHER",
                                  locality="Other County")]
                expected = "a" if i % 2 else None
            elif tier == "F":  # distinctive name spelling variants and a distractor
                aliases = ("Blood Center", "Blood Ctr", "Blood Centre Annex",
                           "Blood Services Centre", "Blood Centre North")
                rows = [candidate("a", name=f"{town} Vale {aliases[(i-1)%5]}",
                                  address=f"{i+40} Fixture Lane", facility_code=""),
                        candidate("b", name=f"{town} Vale Library", address="99 Wrong Lane",
                                  locality="Other County", facility_code="")]
                expected = "a"
            elif i % 2:  # conflicting records of equal strength: no safe choice
                rows = [candidate("a", name=f"{town} Vale Blood Center",
                                  address="41 Fixture Lane", facility_code=""),
                        candidate("b", name=f"{town} Vale Blood Center",
                                  address="42 Fixture Lane", facility_code="")]
                expected = None
            else:  # fresh source, but insufficient evidence that either row is the same facility
                rows = [candidate("a", locality="Other County", facility_code="OTHER",
                                  name="Lakeshore Clinic", address="41 Fixture Lane"),
                        candidate("b", locality="Other Province", facility_code="DIFFERENT",
                                  name="Highland Library", address="42 Fixture Lane")]
                expected = None
            if i % 2 == 0:
                rows.reverse()  # The approved candidate is not always in the same position.
            cases.append(dict(id=cid, data_kind="synthetic", old=old, candidates=rows))
            key[cid] = expected
    return cases, key

if __name__ == "__main__":
    cases, key = fixtures()
    for name, value in (("cases.json",cases),("answer_key.json",key)):
        (ROOT/name).write_text(json.dumps(value,indent=2)+"\n",encoding="utf-8")
