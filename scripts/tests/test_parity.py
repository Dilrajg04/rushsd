"""The Worker's golden fixtures must match what the Python reference produces today."""

from parity import OUT_DIR, build_fixtures


def test_parity_fixtures_are_up_to_date():
    stale = [
        rel for rel, data in build_fixtures().items()
        if not (OUT_DIR / rel).exists() or (OUT_DIR / rel).read_bytes() != data
    ]
    assert not stale, f"Run `python tests/parity.py` to regenerate: {stale}"


def test_parity_fixtures_cover_live_and_schedule():
    import json
    cases = json.loads(build_fixtures()["cases.json"])
    sources = {a["source"] for c in cases["arrivals"] for a in c["expected"]}
    assert sources == {"live", "schedule"}
    assert any(c["expected"] == [] for c in cases["arrivals"])  # UTC terminal case
