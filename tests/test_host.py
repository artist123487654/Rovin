"""Offline host acceptance with RSS and OpenAI-compatible fixtures."""
import json
import os
import tempfile
import threading
import time
import unittest
import urllib.request
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path
from types import SimpleNamespace
from unittest.mock import patch

import rovin
from core import settings
from core.runtime import jobs
from core.tools.radar import cli, sources
from core.tools.radar.db import IntelligenceDB
from server import host, tailnet


class Provider(BaseHTTPRequestHandler):
    def log_message(self,*args):
        pass

    def answer(self,data):
        self.send_response(200)
        self.end_headers()
        self.wfile.write(data if isinstance(data,bytes) else json.dumps(data).encode())

    def do_GET(self):
        if self.path=="/feed":
            return self.answer(b"""<rss version="2.0"><channel><title>Fixture</title>
               <item><title>Local reader release</title><link>https://example.org/v1</link>
               <description>Full text search is available</description></item></channel></rss>""")
        self.answer({"data":[{"id":"screen"},{"id":"editor"}]})

    def do_POST(self):
        data=json.loads(self.rfile.read(int(self.headers["Content-Length"])))
        self.server.calls.append((self.path,data["model"],self.headers.get("Authorization")))
        content={"keep":[{"group_id":1,"priority":"urgent","bucket":"match","urgent":True,
                         "reason":"本地搜索上线","title_zh":"本地阅读器更新"}]}
        self.answer({"choices":[{"message":{"content":json.dumps(content)}}]})


class TestHost(unittest.TestCase):
    def setUp(self):
        folder=tempfile.TemporaryDirectory()
        self.addCleanup(folder.cleanup)
        home=Path(folder.name)
        self.home=home
        for module in (settings,host,jobs,sources,rovin,tailnet):
            swap=patch.object(module,"HOME",home)
            swap.start()
            self.addCleanup(swap.stop)
        for module in (settings,host,jobs,rovin):
            swap=patch.object(module,"WORK",home/"workspace")
            swap.start()
            self.addCleanup(swap.stop)
        for name in ('DEFAULT_SOURCES_PATH','DEFAULT_DB_PATH','DEFAULT_RADAR_PATH','DEFAULT_ME_PATH',
                     'DEFAULT_TRIAGE_PROMPT_PATH','DEFAULT_TRIAGE_CONFIG_PATH'):
            swap=patch.object(cli,name,home/getattr(cli,name).name)
            swap.start()
            self.addCleanup(swap.stop)
        self.provider=ThreadingHTTPServer(("127.0.0.1",0),Provider)
        self.provider.calls=[]
        self.url="http://127.0.0.1:"+str(self.provider.server_port)
        self.token="test-only-connection-1234567890-ABCDEFGHI"
        env=patch.dict(os.environ,{"YOURRADAR_ALLOW_PRIVATE_HOSTS":"1","YOURRADAR_API_KEY":"",
                  "YOURRADAR_API_URL":"","YOURRADAR_TOKEN":self.token,"YOURRADAR_DB":str(home/"radar.db"),
                  "YOURRADAR_SOURCES":str(home/"sources.json")})
        env.start()
        self.addCleanup(env.stop)
        rovin.initialize()
        with IntelligenceDB(home/"radar.db"):
            pass
        (home/"sources.json").write_text("[]")
        self.http=host.server(SimpleNamespace(host="127.0.0.1",port=0,cert=None,key=None))
        for server in (self.provider,self.http):
            threading.Thread(target=server.serve_forever,daemon=True).start()
            self.addCleanup(server.server_close)
            self.addCleanup(server.shutdown)

    def api(self,path,data=None,token=None):
        req=urllib.request.Request("http://127.0.0.1:"+str(self.http.server_port)+"/v1/"+path,
            data=json.dumps(data).encode() if data is not None else None,
            headers={"Authorization":"Bearer "+(token or self.token)})
        with urllib.request.urlopen(req,timeout=5) as r:
            return json.load(r)

    def test_small_batch_uses_publication_time_and_clamps_bad_dates(self):
        with IntelligenceDB(self.home/"radar.db") as db:
            for seq, (name, published, fetched) in enumerate([
                ("archive", "2022", "2026"),
                ("future", "2030", "2023"),
                ("current", "2025", "2026"),
                ("undated", "", "2024"),
            ], start=1):
                db.conn.execute("""INSERT INTO story_groups
                    (canonical_title,norm_title,first_seen_at,last_updated_at,latest_published_at,latest_seq)
                    VALUES (?,?,?,?,?,?)""",(name,name,fetched,fetched,published,seq))
            batch = db.get_untriaged_groups(limit=3, since_hours=None)
            self.assertEqual([g["title"] for g in batch], ["current","undated","future"])

    def test_editions_follow_selection_and_creation_in_beijing(self):
        from datetime import datetime, timezone
        from core.tools.radar.mobile import publish_mobile_bundle
        before = datetime(2026, 12, 28, 15, 59, 59, tzinfo=timezone.utc)
        after = datetime(2026, 12, 28, 16, 0, 0, tzinfo=timezone.utc)
        with IntelligenceDB(self.home/"radar.db") as db:
            for i, moment in enumerate([before, after], start=1):
                db.conn.execute("""INSERT INTO story_groups
                    (id,canonical_title,norm_title,first_seen_at,last_updated_at,latest_seq)
                    VALUES (?,?,?,?,?,?)""", (i,str(i),str(i),"2026","2026",i))
                publish_mobile_bundle(db,{
                    "brief": f"issue-{i}",
                    "reviews":[{"group_id":i, "decision":"selected", "why":"relevant"}],
                    "opportunities":[{"id":str(i),"title":"Example","thesis":"Example","story_ids":[i]}]
                }, now=moment)
            # An edit on the following day must not move both entries to today.
            publish_mobile_bundle(db,{
                "reviews":[{"group_id":1,"decision":"selected","title":"Edited","why":"new"}],
                "opportunities":[{"id":"1","title":"Edited","thesis":"Edited","story_ids":[1]}]
            }, now=after)
        for i, day in enumerate(["2026-12-28","2026-12-29"],start=1):
            response = self.api("mobile?date="+day)
            self.assertEqual(response["brief"], f"issue-{i}")
            self.assertEqual([s["id"] for s in response["stories"]], [i])
            self.assertEqual([o["id"] for o in response["opportunities"]], [str(i)])
            self.assertEqual(response["opportunities"][0]["story_ids"], [i])
        empty = self.api("mobile?date=2026-12-30")
        self.assertEqual((empty["brief"],empty["stories"],empty["opportunities"]), ("",[],[]))

    def test_native_reasoning_levels_are_not_hardcoded(self):
        for effort in ("ultra", "persistent", "future_level"):
            jobs.send("test", effort=effort)
        for invalid in ("--flag", "two words", None, 3):
            with self.assertRaises(ValueError):
                jobs.send("invalid", effort=invalid)

    def test_direct_auth(self):
        peer = {"Node":{"User":7,"Addresses":["100.64.0.2/32"]},"UserProfile":{"ID":7}}
        with patch.object(tailnet,"cli",return_value=peer):
            addr=("100.64.0.2",53232)
            self.assertTrue(tailnet.authorized(7,addr))
            self.assertFalse(tailnet.authorized(6,addr))
            self.assertFalse(tailnet.authorized(7,("100.64.0.3",53232)))
            peer["Node"]["Tags"]=["tag:shared"]
            self.assertFalse(tailnet.authorized(7,addr))
        with patch.object(tailnet,"cli",side_effect=OSError):
            self.assertFalse(tailnet.authorized(7,addr))

        listener=tailnet.Direct(0, host.control)
        self.addCleanup(listener.close)
        with patch.object(tailnet,"identity",return_value=(7,"127.0.0.1")), \
                patch.object(tailnet,"authorized",return_value=True) as check:
            address=listener.manage("enable")["address"]
            def post(path="profile", **headers):
                req=urllib.request.Request("http://"+address+"/v1/control/"+path,
                        data=b"{}",headers={"X-Rovin-Direct":"1",**headers})
                try:
                    with urllib.request.urlopen(req,timeout=3) as res:
                        return res.status
                except urllib.error.HTTPError as exc:
                    with exc:
                        self.assertIn("error", json.load(exc))
                        return exc.code
            self.assertEqual(post(),200)
            # Read every rejected response, including the body, on fresh connections.
            for _ in range(10):
                self.assertEqual(post(Origin="https://example.org"),401)
            self.assertEqual(post(**{"X-Rovin-Direct":""}),401)
            self.assertEqual(post(Host="example.org"),401)
            for cmd in ("direct","invite","revoke"):
                self.assertEqual(post(cmd),403)
            check.return_value=False
            self.assertEqual(post(),401)
            self.assertFalse(listener.manage("stop")["enabled"])

    def test_interactive_approval(self):
        jobs.stop_turn.clear()
        self.addCleanup(jobs.stop_turn.clear)
        for allow in (False, True, None):
            result=[]
            request={"title":"执行命令","detail":"echo test"}
            proc=SimpleNamespace(poll=lambda:None)
            thread=threading.Thread(target=lambda: result.append(jobs.ask("main",request,proc)),daemon=True)
            thread.start()
            for _ in range(100):
                if jobs.approval("main"):
                    break
                time.sleep(.01)
            current=self.api("control/history",{"thread":"main"})["approval"]
            self.assertEqual(current["detail"],"echo test")
            action={"id":current["id"],"allow":allow,"thread":"main"}
            self.assertIn("error",self.api("control/approval",{**action,"thread":"b"*32}))
            self.assertIn("error",self.api("control/approval",{**action,"id":"invalid"}))
            if allow is None:
                jobs.stop_turn.set()
            else:
                self.assertTrue(self.api("control/approval",action)["ok"])
            thread.join(2)
            self.assertEqual(result,[allow is True])
            self.assertIn("error",self.api("control/approval",action))
            self.assertIsNone(jobs.approval("main"))

    def test_host_version(self):
        self.assertEqual(self.api("control/config", {})["hostVersion"], host.HOST_VERSION)

    def test_invitation(self):
        from urllib.error import HTTPError
        code=self.api("control/invite",{})["code"]
        token=self.api("pair",{"code":code},token="none")["token"]
        self.assertTrue(self.api("mobile",token=token)["date"])
        with self.assertRaises(HTTPError):
            self.api("pair",{"code":code})
        with self.assertRaises(HTTPError):
            self.api("control/invite",{},token=token)
        self.api("control/revoke",{})
        with self.assertRaises(HTTPError):
            self.api("mobile",token=token)

    def test_profile(self):
        before=self.api("control/profile",{})
        self.assertIn("text",before)
        new=self.api("control/profile",{"original":before["text"],"text":"# 我\n关注开源"})
        self.assertEqual(new["text"],"# 我\n关注开源")
        conflict=self.api("control/profile",{"original":before["text"],"text":"older"})
        self.assertIn("error",conflict)
        self.assertEqual(self.api("control/profile",{}),new)

    def test_connection(self):
        with self.assertRaises(urllib.error.HTTPError) as failure:
            self.api("control/config",{},"bad")
        self.assertEqual(failure.exception.code,401)
        cfg=self.api("control/config",{})
        self.assertEqual((cfg["agent"],cfg["triage"],cfg["endpoint"]),("","",""))
        cfg.update(engine="api",agent="editor",triage="editor",endpoint=self.url)
        self.assertEqual(self.api("control/save",cfg)["agent"],"editor")
        self.assertNotIn("key",self.api("control/config",{}))
        self.assertFalse(jobs.history())

    def test_independent_models_and_instance_binding(self):
        from core import settings
        from core.tools.radar.mobile import _translator
        from core.tools.radar.triage import TriageConfig
        cfg = dict(engine="api", agent="same", triage="same", endpoint=self.url, key="chat-key")
        self.api("control/save", cfg)
        self.assertEqual(_translator(), ("chat-key", self.url, "same"))
        screen = self.url + "/v2"
        response = self.api("control/save", dict(cfg, key="", triageEndpoint=screen, triageKey="screen-key"))
        self.assertTrue(response["triageHasKey"])
        self.assertNotIn("triageKey", response)
        self.assertEqual(_translator(), ("screen-key", screen, "same"))
        self.assertEqual(TriageConfig.from_env().api_key, "screen-key")
        self.assertEqual(settings.config(True)["key"], "chat-key")
        with patch.object(settings, "safe_open") as op:
            op.return_value.__enter__.return_value.read.return_value = b'{"data":[]}'
            settings.models({"role":"triage"})
            req = op.call_args.args[0]
            self.assertEqual((req.full_url, req.get_header("Authorization")), (screen+"/models","Bearer screen-key"))
            self.assertIn("error",settings.models({"role":"triage","endpoint":self.url}))
        self.api("control/save", dict(cfg, key="", clearKey=True))
        self.assertEqual(_translator(), ("screen-key", screen, "same"))
        self.assertFalse(settings.config()["hasKey"])
        self.api("control/save",dict(cfg,triageEndpoint=screen,clearTriageKey=True))
        self.assertFalse(settings.config()["triageHasKey"])
        self.assertTrue(settings.config()["hasKey"])
        self.assertNotEqual(jobs.session_key({"thread":"main"},cfg),
                            jobs.session_key({"thread":"main"},dict(cfg,nativeId="a"*24)))

    def test_body_timeout_extraction_and_cache(self):
        from core.tools.radar.fetcher import HttpResult
        sources.source_cli(["add",self.url+"/feed","--name","Fixture"])
        self.assertEqual(cli.run_cli(["fetch"]),0)
        with patch("core.tools.radar.fetcher.http_get") as get:
            get.return_value = HttpResult(0, error="timeout", timed_out=True)
            with self.assertRaises(urllib.error.HTTPError) as err:
                self.api("news/1/fetch-body", {})
            self.assertEqual(err.exception.code,504)
            self.assertEqual(json.load(err.exception)["error"],"source_timeout")
            get.return_value = HttpResult(200, body=b"<html></html>")
            with self.assertRaises(urllib.error.HTTPError) as err:
                self.api("news/1/fetch-body", {})
            self.assertEqual(err.exception.code,422)
            with patch("core.tools.radar.mobile.fetch_article_body",return_value="Cached body") as fetch:
                for _ in range(2):
                    self.assertEqual(self.api("news/1/fetch-body", {})["content"],"Cached body")
                fetch.assert_called_once()

    def test_recent_screenings(self):
        self.assertNotIn("screenings", self.api("control/automation", {}))
        def history():
            return self.api("control/automation", {"screenings": True})["screenings"]
        self.assertEqual(history(), [])
        with IntelligenceDB(self.home/"radar.db") as db:
            db.record_triage_run({"started_at": "2026-12-29T23:00:00Z"})
            db.record_triage_run(dict(started_at="2026-12-29T21:00:00Z", batches_failed=1,
                                      error="batch: HTTP 429 private info", summary="private info"))
            db.record_triage_run(dict(started_at="2026-12-29T20:00:00Z", batches_ok=2,
                                      scanned_groups=20, kept_groups=0, dropped_groups=20))
        failed, empty = history()
        self.assertEqual(failed["http"], "429")
        self.assertTrue(failed["failed"])
        self.assertNotIn("private info", json.dumps(failed))
        self.assertEqual((empty["scanned_groups"], empty["kept_groups"]), (20, 0))
        self.assertFalse(empty["failed"])

    def test_feed_to_reader(self):
        cli.save_triage_config_overrides(self.home/"TRIAGE_CONFIG.json", {"enabled":True})
        if os.name!="nt":
            os.environ.update(YOURRADAR_API_KEY="test-secret",YOURRADAR_API_URL=self.url)
        cfg=dict(engine="api",agent="editor",triage="screen",endpoint=self.url)
        if os.name=="nt":
            cfg["key"]="test-secret"
        saved=self.api("control/save",cfg)
        self.assertTrue(saved["hasKey"])
        self.assertNotIn("test-secret",json.dumps(saved))
        self.assertEqual(self.api("control/models",{})["models"],["editor","screen"])
        self.assertIsNone(sources.source_cli(["test",self.url+"/feed"]))
        self.assertEqual(json.loads((self.home/"sources.json").read_text()),[])
        sources.source_cli(["add",self.url+"/feed","--name","Fixture"])
        self.assertEqual(cli.run_cli(["fetch"]),0)
        self.assertEqual(cli.run_cli(["triage","--force"]),0)
        self.assertEqual(self.provider.calls,[("/chat/completions","screen","Bearer test-secret")])
        news=self.api("news")
        self.assertEqual(news["total"],1)
        self.assertEqual(jobs.history(jobs.AUTOMATION)[0]["source"],"radar")
        tasks = self.api("control/automation", {"screenings": True})
        run, = tasks["screenings"]
        self.assertEqual((run["model"], run["scanned_groups"], run["kept_groups"]), ("screen", 1, 1))
        self.assertTrue(run["wake_triggered"])
        self.assertFalse(run["failed"])
        self.assertEqual(tasks["turns"][0]["source"], "radar")
        target=self.home/"post.json"
        target.write_text(json.dumps({"reviews":[{"group_id":1,"decision":"selected","why":"Relevant"}],
            "opportunities":[{"id":"reader","title":"Reader","thesis":"Try offline"}]}))
        self.assertEqual(cli.run_cli(["publish","--file",str(target)]),0)
        snapshot=self.api("mobile")
        self.assertEqual(len(snapshot["stories"]),1)
        feed=snapshot["stats"]["sources"][0]
        self.assertEqual(feed["consecutive_errors"],0)
        self.assertTrue(feed["last_fetch_at"])
        from datetime import datetime, timedelta, timezone
        today=datetime.now(timezone(timedelta(hours=8))).date().isoformat()
        days=self.api("control/week",{"date":today})["days"]
        self.assertEqual(len(days),7)
        self.assertEqual(days[-1],{"date":today,"values":[1,1,1]})
        self.assertEqual(days[-2]["values"],[0,0,0])
        previous=self.api("mobile?date=2025-01-01")["stats"]["sources"][0]
        self.assertEqual(previous["fetched"],0)
        self.assertEqual(previous["last_fetch_at"],feed["last_fetch_at"])
        self.assertNotIn("url",previous)
        self.assertEqual(len(snapshot["opportunities"]),1)
        self.api("control/send",{"text":"What changed?"})
        self.assertEqual(jobs.take(True)["source"],"user")
        jobs.signal_radar()
        self.assertEqual(jobs.take(True)["source"],"radar")
        self.assertIsNone(jobs.take(True))

    def test_desktop_sessions(self):
        cli.save_triage_config_overrides(self.home/"TRIAGE_CONFIG.json", {"enabled":True})
        cfg = dict(engine="api",agent="editor",triage="screen",endpoint=self.url,key="local")
        if os.name!="nt":
            os.environ.update(YOURRADAR_API_KEY="local",YOURRADAR_API_URL=self.url)
            cfg.pop("key")
        self.api("control/save",cfg)
        first = {"thread":"a"*32}
        second = {"thread":"b"*32}
        self.api("control/send",{**first,"text":"one","effort":"medium"})
        self.api("control/send",{**second,"text":"two","files":[{"name":"sample.md","data":"aGVsbG8="}]})
        attachment,=(self.home/"workspace"/"attachments").glob("*/*.md")
        self.assertEqual(attachment.read_bytes(),b"hello")
        jobs.signal_radar()
        self.assertEqual([r["source"] for r in self.api("control/automation",{})["turns"]],["radar"])
        self.assertFalse(self.api("control/history",{})["turns"])
        a = self.api("control/history",first)["turns"][0]
        b = self.api("control/history",second)["turns"][0]
        self.assertEqual(a["activity"]["effort"],"medium")
        self.assertNotEqual(jobs.session_key(a,cfg),jobs.session_key(b,cfg))
        self.assertEqual(self.api("control/history",{**first,"before":a["id"]})["turns"],[])
        self.assertEqual(len(self.api("control/threads",{})["threads"]),2)
        self.assertEqual(jobs.take(True)["prompt"],"one")
        self.api("control/stop",second)
        self.assertFalse(jobs.stop_turn.is_set())
        self.assertEqual(self.api("control/history",second)["turns"][0]["status"],"cancelled")

    def test_thread_management(self):
        cli.save_triage_config_overrides(self.home/"TRIAGE_CONFIG.json", {"enabled":True})
        key = "c"*32
        def change(action, thread=key, **kwargs):
            return self.api("control/thread",dict(action=action,thread=thread,**kwargs))
        jobs.send("first", key)
        self.assertIn("error", change("delete"))
        jobs.stop(key)
        self.assertEqual(change("rename",title="专题")["threads"][0]["title"],"专题")
        self.assertEqual(change("primary")["main"],key)
        self.assertIn("error",change("delete"))
        jobs.signal_radar()
        jobs.cli(["signal","--reason","event"])
        jobs.cli(["wake","--after","1s"])
        with patch.object(time,"time",return_value=time.time()+2):
            jobs.take(False)
        self.assertEqual([r["source"] for r in self.api("control/history",{})["turns"]],
                         ["user"])
        records = self.api("control/automation",{})["turns"]
        self.assertEqual([r["source"] for r in records],["radar","event","wake/1"])
        self.assertEqual(self.api("control/automation",{"stop":records[-1]["id"]})["turns"][-1]["status"],"cancelled")
        self.assertEqual(jobs.history("main"),[])
        change("primary","main")
        with jobs.state() as db:
            db.execute("UPDATE turns SET status='done'")
        self.assertEqual(change("delete")["deleted"][0]["thread"],key)
        with self.assertRaises(ValueError):
            jobs.send("stale client", key)
        self.assertEqual(change("restore")["threads"][0]["title"],"专题")
        self.assertEqual(len(jobs.history(key)),1)
        self.assertIn("error",change("purge"))
        change("delete")
        self.assertEqual(change("purge")["deleted"],[])
        self.assertEqual(jobs.history(key),[])
        self.assertEqual(len(jobs.history(jobs.AUTOMATION)),3)

    def test_new_install_requires_opt_in_and_preserves_edits(self):
        self.assertFalse(self.api("control/schedule",{})["values"]["enabled"])
        self.api("control/save",dict(engine="api",agent="editor",triage="screen",endpoint=self.url,key="test-secret"))
        with patch.object(cli,"fetch_sources") as fetch:
            rovin.collect_once(threading.Event())
            fetch.assert_not_called()
        files = {"workspace/docs/ME.md":"My profile", "workspace/docs/workdesk/note.md":"draft",
                 "sources.json":"[]", "TRIAGE_CONFIG.json":'{"fetch_interval_minutes":123}',
                 "TRIAGE_PROMPT.md":"custom", "workspace/docs/GUIDE.md":"custom guide"}
        for file, body in files.items():
            (self.home/file).write_text(body, encoding="utf-8")
        rovin.initialize()
        for file, body in files.items():
            self.assertEqual((self.home/file).read_text(encoding="utf-8"), body)
        self.assertTrue(self.api("control/schedule",{})["values"]["enabled"])

    def test_collection_switch_and_order(self):
        stop = threading.Event()
        path = self.home / "TRIAGE_CONFIG.json"
        path.write_text('{"triage_interval_minutes":300,"analysis_interval_hours":2}')
        self.api("control/save",dict(engine="api",agent="editor",triage="screen",endpoint=self.url,key="test-secret"))
        (self.home/"sources.json").write_text(json.dumps([
            {"id":"x","url":self.url+"/feed"}, {"id":"y","url":self.url+"/feed"}]))
        events = []
        def fetched(db, sources, **kwargs):
            result = real_fetch(db, sources, **kwargs)
            events.append(("fetched",result["ok"]))
            return result
        real_fetch = cli.fetch_sources
        real_screen = cli.run_triage
        def screened(*args, **kwargs):
            events.append(("screen",len(args[0].untriaged_ids())))
            return real_screen(*args, **kwargs)
        with patch.object(cli,"fetch_sources",side_effect=fetched), patch.object(cli,"run_triage",side_effect=screened):
            cli.run_cli(["triage-config","--pause"])
            rovin.collect_once(stop)
            self.assertEqual(events,[])
            self.assertFalse(jobs.signal_radar())
            cli.run_cli(["triage-config","--resume"])
            rovin.collect_once(stop)
            self.assertEqual(events,[("fetched",2),("screen",1)])
            self.assertEqual(len(self.provider.calls),1)
            rovin.collect_once(stop)
            self.assertEqual(events[-1],("fetched",0))
            self.assertEqual(len(events),3)
        jobs.take(False)
        with patch.object(time,"time",return_value=time.time()+7201):
            jobs.take(False)
        original = self.api("control/schedule",{})["values"]
        self.api("control/schedule",dict(original=original,values=dict(original,enabled=False)))
        self.assertIsNone(jobs.take(True))
        self.assertEqual(jobs._analysis_config(),(False,0))
        jobs.cli(["wake","--every","2h"])
        with patch.object(time,"time",return_value=time.time()+7201):
            self.assertEqual(jobs.take(True)["source"],"wake/1")

    def test_staggered_sources_finish_together_even_with_a_failed_source(self):
        cli.save_triage_config_overrides(self.home/"TRIAGE_CONFIG.json", {"enabled":True})
        self.api("control/save",dict(engine="api",agent="editor",triage="screen",endpoint=self.url,key="test-secret"))
        path = self.home/"sources.json"
        path.write_text(json.dumps([
            {"id":"x","url":self.url+"/feed"}, {"id":"y","url":self.url+"/invalid-feed"}]))
        with IntelligenceDB(self.home/"radar.db") as db:
            db.sync_sources(cli.configured_sources(path))
            with db.conn:
                db.conn.execute("UPDATE sources SET last_fetch_at=strftime('%Y-%m-%dT%H:%M:%SZ','now','-61 minutes') WHERE id='x'")
                db.conn.execute("UPDATE sources SET last_fetch_at=strftime('%Y-%m-%dT%H:%M:%SZ','now','-55 minutes') WHERE id='y'")
        rovin.collect_once(threading.Event())
        with IntelligenceDB(self.home/"radar.db") as db:
            x, y = db.get_source_state("x"), db.get_source_state("y")
            self.assertEqual(x["last_fetch_at"],y["last_fetch_at"])
            self.assertEqual(y["consecutive_errors"],1)
            self.assertEqual(x["consecutive_errors"],0)
            self.assertEqual(db.untriaged_ids(),[])
        self.assertEqual(len(self.provider.calls),1)

    def test_paused_collector_only_runs_local_retention(self):
        cli.save_triage_config_overrides(self.home/"TRIAGE_CONFIG.json", {"enabled":False})
        stop = threading.Event()
        with patch.object(cli,"fetch_sources") as fetch, patch.object(cli,"run_triage") as screen, \
             patch.object(IntelligenceDB,"prune_old_items") as prune, patch.object(stop,"wait",side_effect=lambda _:stop.set()):
            rovin.collect(stop)
            fetch.assert_not_called()
            screen.assert_not_called()
            prune.assert_called_once()

    def test_pause_while_fetching(self):
        cli.save_triage_config_overrides(self.home/"TRIAGE_CONFIG.json", {"enabled":True})
        def pause(*args, **kwargs):
            cli.save_triage_config_overrides(self.home/"TRIAGE_CONFIG.json", {"enabled":False})
            return {"attempted":1}
        self.api("control/save",dict(engine="api",agent="editor",triage="screen",endpoint=self.url,key="local"))
        with patch.object(cli,"fetch_sources",side_effect=pause), patch.object(cli,"run_triage") as screen:
            rovin.collect_once(threading.Event())
            screen.assert_not_called()

    def test_shared_schedule(self):
        path = self.home/"TRIAGE_CONFIG.json"
        path.write_text('{"max_groups":12,"triage_interval_minutes":360}')
        original = self.api("control/schedule",{})["values"]
        self.assertNotIn("triage_interval_minutes",original)
        self.assertEqual(original["fetch_interval_minutes"],60)
        updated = dict(original,fetch_interval_minutes=15,keep_days=30,analysis_interval_hours=2)
        for key,value in (("fetch_interval_minutes",0),("keep_days",-1),("analysis_interval_hours",.01)):
            self.assertIn("error",self.api("control/schedule",dict(original=original,values={**updated,key:value})))
        self.assertEqual(self.api("control/schedule",dict(original=original,values=updated))["values"],updated)
        self.assertEqual(json.loads(path.read_text())["max_groups"],12)
        self.assertNotIn("triage_interval_minutes",json.loads(path.read_text()))
        self.assertIn("error",self.api("control/schedule",dict(original=original,values=updated)))
        (self.home/"sources.json").write_text(json.dumps([
            {"id":"x","url":"https://example.org/1","interval_minutes":10},
            {"id":"y","url":"https://example.org/2","interval_minutes":240}]))
        self.assertEqual([x["interval_minutes"] for x in cli.configured_sources(self.home/"sources.json")],[15,15])
        jobs.take(False)
        with patch.object(time,"time",return_value=time.time()+7201):
            self.assertEqual(jobs.take(True)["source"],"wake/-1")
            self.assertIsNone(jobs.take(True))
        cli.run_cli(["triage-config","--set-analysis-hours","0","--set-fetch-interval","42","--set-keep-days","0"])
        reread=self.api("control/schedule",{})["values"]
        self.assertEqual(reread["fetch_interval_minutes"],42)
        self.assertEqual(reread["keep_days"],0)
        jobs.take(False)
        with jobs.state() as db:
            self.assertIsNone(db.execute("SELECT * FROM jobs WHERE id=-1").fetchone())

    def test_auto_approval_scope(self):
        from io import StringIO
        class Stream(StringIO):
            def close(self):
                pass
        for source, mode, expected in (("user","auto",True),("user",False,False),("radar","auto",False)):
            jobs.send("test",review=mode)
            row=dict(jobs.take(True))
            row["source"]=source
            output=Stream()
            request={"approval":{"id":7,"title":"执行操作","detail":"demo"}}
            fake=SimpleNamespace(stdin=output,stdout=[json.dumps(request),'{"done":true}'],
                                 poll=lambda:None,wait=lambda n:0)
            with patch.object(jobs.subprocess,"Popen",return_value=fake),patch.object(jobs,"ask",side_effect=AssertionError):
                jobs.execute(row,dict(engine="opencode",agent="sample",endpoint=""))
            self.assertIs(json.loads(output.getvalue().splitlines()[1])["allow"],expected)

    def test_timer(self):
        jobs.cli(["wake","--every","2h"])
        with patch.object(time,"time",return_value=time.time()+7400):
            self.assertIsNone(jobs.take(False))
            self.assertEqual(jobs.take(True)["source"],"wake/1")
            self.assertIsNone(jobs.take(True))
