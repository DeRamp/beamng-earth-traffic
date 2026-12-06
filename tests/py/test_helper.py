"""The Earth Traffic helper (helper/earth_traffic_helper.py) against a fake server: reports, stats, the queue,
cleaning, the bundle size cap, and one real round trip over its local socket."""
import base64
import gzip
import io
import json
import os
import socket
import sys
import tempfile
import threading
import unittest
import urllib.error

sys.path.insert(0, os.path.join(os.path.dirname(__file__), "..", "..", "helper"))
import earth_traffic_helper as H  # noqa: E402

RID = "0123456789abcdef0123456789abcdef"


class FakeServer:
    """Stands in for urlopen: answers by path, records what was posted."""
    def __init__(self):
        self.posts = []
        self.down = False
        self.status = {"/v1/report": (200, {"ok": True, "status": "issue", "issue": 7}), "/v1/events": (204, None)}

    def __call__(self, req, timeout):
        if self.down:
            raise urllib.error.URLError("offline")
        path = req.full_url.split("workers.dev", 1)[-1] if "workers.dev" in req.full_url else req.full_url[len("http://s"):]
        body = json.loads(req.data.decode("utf-8"))
        self.posts.append((path, body))
        st, answer = self.status[path]
        raw = b"" if answer is None else json.dumps(answer).encode()
        if st >= 400:
            raise urllib.error.HTTPError(req.full_url, st, "x", {}, io.BytesIO(raw))
        r = io.BytesIO(raw)
        r.status = st
        return _Ctx(r)


class _Ctx:
    def __init__(self, r):
        self.r = r

    def __enter__(self):
        return self.r

    def __exit__(self, *a):
        return False


def report(**kw):
    r = {"id": RID, "text": "Cars in the wrong lane at C:\\Users\\aidan\\x", "category": "lanes", "mod": "1.0.0",
         "screenshot": False, "gps": True, "bundle": {"logs": {"log": "line by bob@example.com from 10.0.0.2\n" * 3},
                                                       "gps": {"lat": 40.75, "lon": -111.9}}}
    r.update(kw)
    return r


class HelperTest(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        self.fake = FakeServer()
        self.h = H.Helper("http://s", self.tmp.name, opener=self.fake)

    def tearDown(self):
        self.tmp.cleanup()

    def test_report_sent_with_reporter_and_bundle(self):
        a = self.h.handle({"op": "report", "report": report()})
        self.assertEqual(a, {"ok": True, "status": "issue", "issue": 7})
        path, body = self.fake.posts[0]
        self.assertEqual(path, "/v1/report")
        self.assertEqual(body["app"], "traffic")
        self.assertRegex(body["reporter"], r"^[0-9a-f]{32}$")
        self.assertNotIn("aidan", body["text"])
        self.assertIn("<user>", body["text"])
        b = json.loads(gzip.decompress(base64.b64decode(body["bundle"])))
        self.assertEqual(b["gps"], {"lat": 40.75, "lon": -111.9})            # GPS kept: the private bundle
        self.assertNotIn("bob@example.com", b["logs"]["log"])
        self.assertNotIn("10.0.0.2", b["logs"]["log"])
        # the reporter number stays the same across restarts
        again = H.Helper("http://s", self.tmp.name, opener=self.fake)
        self.assertEqual(again.reporter, body["reporter"])

    def test_report_queued_when_offline_then_sent(self):
        self.fake.down = True
        a = self.h.handle({"op": "report", "report": report()})
        self.assertEqual(a["status"], "queued")
        self.assertEqual(len(self.h.queued()), 1)
        self.assertEqual(self.h.flush_queue(), 0)
        self.fake.down = False
        self.assertEqual(self.h.flush_queue(), 1)
        self.assertEqual(self.h.queued(), [])

    def test_limited_report_kept_without_using_tries(self):
        self.fake.status["/v1/report"] = (429, {"ok": False, "error": "three a day", "later": True})
        self.assertEqual(self.h.handle({"op": "report", "report": report()})["status"], "queued")
        for _ in range(H.MAX_TRIES + 2):
            self.h.flush_queue()
        self.assertEqual(len(self.h.queued()), 1)

    def test_refused_report_not_queued(self):
        self.fake.status["/v1/report"] = (400, {"ok": False, "error": "bad bundle"})
        a = self.h.handle({"op": "report", "report": report()})
        self.assertFalse(a["ok"])
        self.assertEqual(self.h.queued(), [])

    def test_report_needs_id(self):
        self.assertFalse(self.h.handle({"op": "report", "report": report(id="x")})["ok"])

    def test_screenshot_read_only_from_reports_folder(self):
        d = os.path.join(self.tmp.name, "hwTraffic", "reports")
        os.makedirs(d)
        shot = os.path.join(d, RID + ".jpg")
        with open(shot, "wb") as f:
            f.write(b"\xff\xd8jpeg")
        self.h.handle({"op": "report", "report": report(screenshot=True), "screenshot": shot})
        b = json.loads(gzip.decompress(base64.b64decode(self.fake.posts[-1][1]["bundle"])))
        self.assertEqual(base64.b64decode(b["screenshot_jpg_b64"]), b"\xff\xd8jpeg")
        other = os.path.join(self.tmp.name, "secret.jpg")
        with open(other, "wb") as f:
            f.write(b"x")
        self.h.handle({"op": "report", "report": report(screenshot=True), "screenshot": other})
        b = json.loads(gzip.decompress(base64.b64decode(self.fake.posts[-1][1]["bundle"])))
        self.assertNotIn("screenshot_jpg_b64", b)

    def test_bundle_shrinks_to_fit(self):
        noise = base64.b64encode(os.urandom(1500 * 1024)).decode()
        packed = H.Helper._pack({"logs": {"log": noise}, "screenshot_jpg_b64": noise})
        z = base64.b64decode(packed)
        self.assertLessEqual(len(z), H.BUNDLE_MAX)
        b = json.loads(gzip.decompress(z))
        self.assertNotIn("screenshot_jpg_b64", b)
        self.assertEqual(b["screenshot_dropped"], "too big")

    def test_stats(self):
        ev = [{"event": "session_start", "session": RID}]
        self.assertEqual(self.h.handle({"op": "stats", "events": ev}), {"ok": True})
        self.assertEqual(self.fake.posts[-1], ("/v1/events", {"app": "traffic", "events": ev}))
        self.assertNotIn("reporter", self.fake.posts[-1][1])                  # never with stats
        self.fake.down = True
        self.assertEqual(self.h.handle({"op": "stats", "events": ev}), {"ok": True, "queued": True})
        self.assertFalse(self.h.handle({"op": "stats", "events": []})["ok"])

    def test_clean_keeps_version_numbers(self):
        self.assertEqual(H.clean("BeamNG.drive 0.40.6.0"), "BeamNG.drive 0.40.6.0")    # (the issue showed "?")
        self.assertEqual(H.clean("v1.2.3.4 and 1.2.3.4.5"), "v1.2.3.4 and 1.2.3.4.5")
        self.assertEqual(H.clean("from 192.168.1.20:80"), "from <ip>:80")
        self.assertEqual(H.clean("10.0.0.1"), "<ip>")

    def test_tester_file_marks_every_send(self):
        ev = [{"event": "session_start", "session": RID}]
        self.h.handle({"op": "stats", "events": ev})
        self.assertNotIn("test", self.fake.posts[-1][1])
        open(os.path.join(self.tmp.name, "tester"), "w").close()       # (no restart needed)
        self.assertTrue(self.h.handle({"op": "hello"})["tester"])
        self.h.handle({"op": "stats", "events": ev})
        self.assertIs(self.fake.posts[-1][1]["test"], True)
        self.h.handle({"op": "report", "report": {"id": RID, "text": "x happened"}})
        self.assertEqual(self.fake.posts[-1][0], "/v1/report")
        self.assertIs(self.fake.posts[-1][1]["test"], True)

    def test_unknown_op(self):
        self.assertFalse(self.h.handle({"op": "rm"})["ok"])
        self.assertEqual(self.h.handle({"op": "hello"})["version"], H.VERSION)

    def test_socket_round_trip(self):
        srv = H.serve(self.h, 0)
        port = srv.server_address[1]
        t = threading.Thread(target=srv.serve_forever, daemon=True)
        t.start()
        try:
            s = socket.create_connection(("127.0.0.1", port), timeout=5)
            s.sendall((json.dumps({"id": 3, "op": "hello"}) + "\n").encode())
            line = s.makefile().readline()
            a = json.loads(line)
            self.assertEqual((a["id"], a["ok"], a["version"]), (3, True, H.VERSION))
            s.close()
        finally:
            srv.shutdown()
            srv.server_close()


    def test_clean_is_fast_on_long_tokens(self):
        # issue #80: the email pattern was tried from every position of a long run (32 KB: 5 s, a log: minutes)
        import time
        t = time.time()
        out = H.clean("a" * 300000 + " joe.b+x@ex-ample.co.uk")
        self.assertLess(time.time() - t, 0.5)
        self.assertTrue(out.endswith(" <email>"))

class TriageFetchTest(unittest.TestCase):
    """tools/triage/fetch_bundles.py: the report id from an issue body, and a bundle unpacked with its screenshot."""
    def test_ids_and_unpack(self):
        sys.path.insert(0, os.path.join(os.path.dirname(__file__), "..", "..", "tools", "triage"))
        import fetch_bundles as F
        self.assertEqual(F.report_ids("text\n<!-- hwtraffic-report:%s -->" % RID), [RID])
        self.assertEqual(F.report_ids("<!-- hwtraffic-report:nothex -->"), [])
        raw = gzip.compress(json.dumps({"gps": {"lat": 1}, "screenshot_jpg_b64": base64.b64encode(b"jpg").decode()}).encode())
        with tempfile.TemporaryDirectory() as d:
            b = F.unpack(raw, os.path.join(d, "7", RID))
            self.assertNotIn("screenshot_jpg_b64", b)
            with open(os.path.join(d, "7", RID, "screenshot.jpg"), "rb") as f:
                self.assertEqual(f.read(), b"jpg")


class FakeBridgeServer:
    def __init__(self):
        self.posts = []
        self.down = False
        self.status = 201

    def __call__(self, req, timeout=10):
        if self.down:
            raise urllib.error.URLError("bridge collector down")
        body = json.loads(req.data.decode("utf-8"))
        self.posts.append((req.full_url, body))
        out = {
            "ok": True,
            "id": "br-1",
            "issueNumber": 42,
            "issueUrl": "https://github.com/CodeWMLandfill/BeamNG-Earth-Bridge-Rail-Fixes/issues/42",
        }
        raw = json.dumps(out).encode("utf-8")
        if self.status >= 400:
            raise urllib.error.HTTPError(req.full_url, self.status, "err", {}, io.BytesIO(raw))
        r = io.BytesIO(raw)
        r.status = self.status
        return _Ctx(r)


class BridgeReportTest(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        self.main = FakeServer()
        self.bridge = FakeBridgeServer()

        def opener(req, timeout=10):
            if "bridge.example.test" in req.full_url:
                return self.bridge(req, timeout=timeout)
            return self.main(req, timeout)

        self.h = H.Helper(
            "http://s",
            self.tmp.name,
            opener=opener,
            bridge_url="https://bridge.example.test/report",
        )

    def tearDown(self):
        self.tmp.cleanup()

    def _bridge_report(self):
        return {
            "id": RID,
            "category": "bridge",
            "screenshot": True,
            "text": "Deck seam step near bob@example.com at 192.168.1.9",
            "mod": "1.0.0",
            "earth": "1.11.0",
            "sourceMod": "hwTraffic",
            "anchorId": "anc-42",
            "bridgeFixesInstalled": True,
            "bridgeFixesState": "active",
            "bridgeFixesVersion": "2.0.1",
            "situation": {
                "vehicle": "etk800",
                "nearest": {"wayId": "123", "roadName": "I-80", "surface": "asphalt"},
            },
            "bundle": {
                "gps": {"lat": 40.7608, "lon": -111.891, "alt": 1290.5, "heading": 90.0, "speedMs": 27.5},
                "camera": {"lat": 40.7607, "lon": -111.8912, "alt": 1294.0, "yaw": 88.0},
            },
        }

    def test_bridge_report_routes_to_collector_without_test_flag(self):
        open(os.path.join(self.tmp.name, "tester"), "w").close()
        rdir = os.path.join(self.tmp.name, "hwTraffic", "reports")
        os.makedirs(rdir, exist_ok=True)
        shot = os.path.join(rdir, f"{RID}.jpg")
        with open(shot, "wb") as f:
            f.write(b"\xff\xd8\xff\xd9")
        res = self.h.handle({"op": "report", "report": self._bridge_report(), "screenshot": shot})
        self.assertTrue(res["ok"])
        self.assertEqual(res["issue"], 42)
        self.assertIn("BeamNG-Earth-Bridge-Rail-Fixes/issues/42", res["issueUrl"])
        self.assertEqual(self.main.posts, [])
        self.assertEqual(len(self.bridge.posts), 1)
        url, body = self.bridge.posts[0]
        self.assertEqual(url, "https://bridge.example.test/report")
        self.assertEqual(body["kind"], "bridge")
        self.assertEqual(body["addonId"], "hwTraffic")
        self.assertEqual(body["sourceMod"], "hwTraffic")
        self.assertEqual(body["lat"], 40.7608)
        self.assertEqual(body["lon"], -111.891)
        self.assertEqual(body["bridgeFixesInstalled"], True)
        self.assertEqual(body["bridgeFixesState"], "active")
        self.assertEqual(body["bridgeFixesVersion"], "2.0.1")
        self.assertEqual(body["anchorId"], "anc-42")
        self.assertEqual(body["earthVersion"], "1.11.0")
        self.assertEqual(body["addonVersion"], "1.0.0")
        self.assertTrue(body["screenshot"].startswith("data:image/jpeg;base64,"))
        self.assertNotIn("test", body)
        self.assertNotIn("bob@example.com", body["summary"])
        self.assertNotIn("192.168.1.9", body["note"])

    def test_bridge_report_queues_offline_and_flushes(self):
        self.bridge.down = True
        res = self.h.handle({"op": "report", "report": self._bridge_report()})
        self.assertTrue(res["ok"])
        self.assertEqual(res["status"], "queued")
        self.assertEqual(len(self.bridge.posts), 0)
        qdir = os.path.join(self.tmp.name, "queue")
        files = os.listdir(qdir)
        self.assertEqual(len(files), 1)
        with open(os.path.join(qdir, files[0])) as f:
            qentry = json.load(f)
        self.assertEqual(qentry["kind"], "bridge_report")
        self.bridge.down = False
        self.h.flush_queue()
        self.assertEqual(len(self.bridge.posts), 1)
        self.assertEqual(os.listdir(qdir), [])


if __name__ == "__main__":
    unittest.main()
