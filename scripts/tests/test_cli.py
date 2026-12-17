import json

import pytest

from rushsd import cli, realtime

from conftest import CENTRAL, local, make_feed

NOW = local(2026, 12, 16, 7, 50)


@pytest.fixture(autouse=True)
def isolated_env(monkeypatch):
    """Never read the developer's real .env or hit the network in tests."""
    monkeypatch.setattr(cli, "load_dotenv", lambda *a, **k: None)
    monkeypatch.delenv("MTS_API_KEY", raising=False)
    monkeypatch.delenv("MTS_ALERTS_KEY", raising=False)

    def no_network(*a, **k):
        raise AssertionError("tests must not touch the network")

    monkeypatch.setattr(realtime, "fetch", no_network)


@pytest.fixture
def static_path(tmp_path, gtfs_zip):
    out = tmp_path / "static.json"
    assert cli.main(["build-static", "--gtfs", str(gtfs_zip), "--out", str(out)]) == 0
    return out


def run_json(capsys, *args):
    capsys.readouterr()
    code = cli.main(list(args))
    return code, json.loads(capsys.readouterr().out)


def test_build_static_writes_compact_json(static_path):
    data = json.loads(static_path.read_text())
    assert data["version"] == 1 and len(data["stops"]) == 3


def test_arrivals_without_key_falls_back_to_schedule(static_path, capsys):
    code, out = run_json(capsys, "--static", str(static_path), "arrivals",
                         "--stop", "Central", "--json", "--now", str(NOW))
    assert code == 0
    assert out["stopId"] == CENTRAL and out["source"] == "schedule"
    assert [a["tripId"] for a in out["arrivals"]] == ["T_WK1", "T_WK3", "T_WK2"]


def test_arrivals_with_replayed_feed_is_live(static_path, tmp_path, capsys):
    pb = tmp_path / "feed.pb"
    pb.write_bytes(make_feed({"trip_id": "T_WK1", "delay": 60}, timestamp=NOW - 10).SerializeToString())
    code, out = run_json(capsys, "--static", str(static_path), "arrivals", "--stop", CENTRAL,
                         "--json", "--now", str(NOW), "--feed", str(pb))
    assert code == 0
    assert out["source"] == "live" and out["feedTimestamp"] == NOW - 10
    assert out["arrivals"][0] == {
        "tripId": "T_WK1", "arrivalTime": local(2026, 12, 16, 8, 6),
        "headsign": "San Ysidro", "direction": 0, "source": "live", "delaySeconds": 60,
    }


def test_feed_failure_falls_back_instead_of_crashing(static_path, monkeypatch, capsys):
    monkeypatch.setenv("MTS_API_KEY", "fake")

    def boom(key):
        raise ConnectionError("down")

    monkeypatch.setattr(realtime, "fetch_trip_updates", boom)
    code, out = run_json(capsys, "--static", str(static_path), "arrivals",
                         "--stop", "Central", "--json", "--now", str(NOW))
    assert code == 0 and out["source"] == "schedule" and out["arrivals"]


def test_headsign_filter_and_limit(static_path, capsys):
    code, out = run_json(capsys, "--static", str(static_path), "arrivals", "--stop", "Central",
                         "--headsign", "ysidro", "--limit", "1", "--json", "--now", str(NOW))
    assert [a["tripId"] for a in out["arrivals"]] == ["T_WK1"]


def test_unknown_stop_exits_with_error(static_path, capsys):
    assert cli.main(["--static", str(static_path), "arrivals", "--stop", "Mars"]) == 2


def test_human_output_marks_schedule_times(static_path, capsys):
    cli.main(["--static", str(static_path), "arrivals", "--stop", "Central", "--now", str(NOW)])
    captured = capsys.readouterr()
    assert "15 min" in captured.out and "(sched)" in captured.out
    assert "MTS_API_KEY not set" in captured.err


def test_alerts_requires_key(static_path):
    assert cli.main(["--static", str(static_path), "alerts"]) == 2
