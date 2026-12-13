import unittest
import json
from pathlib import Path
from tempfile import TemporaryDirectory
from copy import deepcopy
from pilot import fit, read, recommend, totals, valid_source, prepare

class LocalPilot(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.cases,cls.key,cls.model=read("cases.json"),read("answer_key.json"),fit()

    def test_fixtures_and_provenance(self):
        self.assertEqual(len(self.cases),30)
        for case in self.cases:
            for row in case["candidates"]:
                self.assertTrue(valid_source(row))
            d=recommend(case,self.model)
            if d["action"]=="update":
                source=next(r for r in case["candidates"] if r["id"]==d["candidate_id"])
                self.assertEqual(d["proposed_value"],source["address"])
                for k in ("source_url","evidence_date","evidence"):
                    self.assertEqual(d[k],source[k])
                self.assertEqual(d["review_status"],"pending_review")
                self.assertTrue(d["directions_review_required"])

    def test_all_routes_and_quality(self):
        rows=[recommend(c,self.model) for c in self.cases]
        for method in ("exact","local_logistic","abstain"):
            self.assertEqual(sum(d["method"]==method for d in rows),10)
        self.assertEqual(totals({r["case_id"]:r["candidate_id"] if r["action"]=="update" else None
                                 for r in rows},self.key),
                         dict(correct_changes=15,missed_changes=0,unsupported_suggestions=0,expected_changes=15))

    def test_equal_identity_candidates_cannot_auto_match(self):
        case=deepcopy(self.cases[0]); duplicate=deepcopy(case["candidates"][0])
        duplicate["id"]="c"; case["candidates"].append(duplicate)
        self.assertEqual(recommend(case,self.model)["action"],"abstain")

    def test_invalid_provenance_cannot_generate_update(self):
        case=deepcopy(self.cases[0])
        case["candidates"][0]["evidence_date"]="unknown"
        self.assertEqual(recommend(case,self.model)["action"],"abstain")

    def test_non_synthetic_rejected(self):
        with self.assertRaises(ValueError):
            recommend(self.cases[0]|{"data_kind":"real"},self.model)

    def test_balanced_review_packs(self):
        drafts=[recommend(c,self.model) for c in self.cases]
        with TemporaryDirectory() as temp:
            root=Path(temp)
            prepare(root,self.cases,drafts)
            across={"manual":set(),"assisted":set()}
            for who in ("A","B"):
                seen=set()
                for arm in ("manual","assisted"):
                    pack=json.loads((root/f"reviewer_{who}"/f"{arm}_pack.json").read_text())
                    ids={c["id"] for c in pack}
                    self.assertEqual(len(pack),15)
                    self.assertEqual(len(ids),15)
                    self.assertTrue(seen.isdisjoint(ids))
                    self.assertTrue(across[arm].isdisjoint(ids))
                    self.assertTrue(all(("suggestion" in c)==(arm=="assisted") for c in pack))
                    self.assertTrue(all("expected" not in c for c in pack))
                    self.assertIn(sum(self.key[cid] is not None for cid in ids),(7,8))
                    seen.update(ids)
                    across[arm].update(ids)
                self.assertEqual(seen,self.key.keys())
            self.assertEqual(across["manual"],across["assisted"])

    def test_wrong_replacement_counts_as_missed_and_unsupported(self):
        self.assertEqual(totals({"x":"b"},{"x":"a"}),
                         dict(correct_changes=0,missed_changes=1,unsupported_suggestions=1,expected_changes=1))

if __name__=="__main__":
    unittest.main()
