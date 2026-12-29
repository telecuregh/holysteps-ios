"""Local checks. Deliberately replace all remote operations before loading either script."""
import contextlib
import hashlib
import io
from pathlib import Path
import os
import runpy
import sys
import types
import unittest
from unittest.mock import patch


def execute(script, respond):
    calls = []
    def fake(method, path, token, body=None):
        if method != "GET":
            calls.append((method, path, body["data"]))
        return {"data": respond(method, path, body["data"] if body else {})}

    stub = types.SimpleNamespace(api=fake, make_jwt=lambda *_: "fixture")
    env = dict(ASC_KEY_ID="", ASC_ISSUER_ID="", ASC_KEY_P8="", ENABLE_COMPLETE="yes")
    with patch.dict(sys.modules, submit_review=stub), patch.dict(os.environ, env), \
            patch("time.sleep"), contextlib.redirect_stdout(io.StringIO()):
        try:
            runpy.run_path(".github/scripts/" + script + "_complete.py")
        except SystemExit as e:
            if e.code is not None and not str(e.code).startswith("::error::"):
                raise
            return calls, e.code is None
    return calls, True


def data(identifier, **fields):
    return {"id": identifier, "attributes": fields}


def review(scenario):
    waiting = "WAITING_FOR_REVIEW"
    state = "IN_REVIEW" if scenario == "active" else waiting
    mode = "AFTER_APPROVAL" if scenario == "automatic" else "MANUAL"
    build = {"other":"1229", "already":"1235"}.get(scenario, "1234")
    new_items = []

    def respond(method, path, body):
        nonlocal state, build
        p = path.split("?")[0]
        version = data("ver", versionString="1.4.416", appStoreState=state, releaseType=mode)
        item = {"relationships":{"appStoreVersion":{"data":{"id":"another" if scenario=="wrong" else "ver"}}}}
        if p == "/builds":
            return [data("1235", version="1235", processingState="VALID", expired=scenario=="expired")]
        if p == "/builds/1235/preReleaseVersion":
            return data("release", version="1.4.416")
        if p == "/apps/6839025082/appStoreVersions":
            return [version]
        if p == "/appStoreVersions/ver/build":
            return data(build, version=build)
        if p == "/appStoreVersions/ver":
            if method == "PATCH":
                build = body["relationships"]["build"]["data"]["id"]
            return version
        if p == "/reviewSubmissions":
            if method == "POST":
                return data("new", state="READY_FOR_REVIEW")
            return [data("old", state=state)] if state==waiting else []
        if p == "/reviewSubmissions/old/items":
            return [item]
        if p == "/reviewSubmissions/old":
            if method == "PATCH":
                assert body["attributes"] == {"canceled":True}
                state = "DEVELOPER_REJECTED"
            return data("old", state="IN_REVIEW" if scenario=="race" else state)
        if p == "/reviewSubmissions/new/items":
            return new_items
        if p == "/reviewSubmissionItems":
            new_items.append(item)
            return item
        if p == "/reviewSubmissions/new":
            assert build=="1235" and body["attributes"] == {"submitted":True}
            state = waiting
            return data("new", state=state)
        raise AssertionError((method,p))

    return execute("review",respond)


def activate(scenario):
    enabled=set()
    terms=["monthly","yearly"]
    def respond(method,path,body):
        parts=path.split("/")
        if path.endswith("subscriptionGroups?limit=50"):
            return [data("group")]
        if path.endswith("/subscriptions?limit=100"):
            return [data(t,productId="com.holysteps.app.complete."+t,state="APPROVED") for t in terms]
        if parts[1]=="subscriptions":
            t=parts[2]
            if parts[3]=="images":
                md5=hashlib.md5(Path("Store/Promotions/complete-"+t+".png").read_bytes()).hexdigest()
                return [data(t,state="APPROVED",sourceFileChecksum="wrong" if scenario=="art" else md5)]
            if "Localizations" in path:
                return [data(t,state="WAITING_FOR_REVIEW" if scenario=="label" else "APPROVED",locale="en-US",name="HolySteps Complete "+t.title())]
            if parts[3]=="promotedPurchase":
                return data(t,state="IN_REVIEW" if scenario=="pending" and t=="yearly" else "APPROVED",
                            enabled=scenario=="already",visibleForAllUsers=True)
        if parts[1]=="promotedPurchases":
            if method=="PATCH":
                assert body["attributes"]=={"enabled":True}
                enabled.add(parts[2])
            return data(parts[2], enabled=parts[2] in enabled or scenario=="already")
        if parts[1]=="apps" and "appStoreVersions" in path:
            return [data("ver",versionString="1.4.416",appStoreState="PENDING_DEVELOPER_RELEASE" if scenario=="held" else "READY_FOR_SALE")]
        if path=="/appStoreVersions/ver/build":
            return data("app",version="1234" if scenario=="old" else "1235",processingState="VALID")
        raise AssertionError((method,path))
    return execute("activate",respond)


class Check(unittest.TestCase):
    def test_review(self):
        for case in ["automatic","other","wrong","race","expired","active","already","ok"]:
            with self.subTest(case=case):
                calls, ok=review(case)
                self.assertEqual(ok, case in ["already","ok"])
                self.assertEqual(len(calls),5 if case=="ok" else 0)

    def test_activation(self):
        for case in ["art","label","pending","held","old","already","ok"]:
            with self.subTest(case=case):
                calls, ok=activate(case)
                self.assertEqual(ok, case in ["already","ok"])
                self.assertEqual(len(calls),2 if case=="ok" else 0)


if __name__=="__main__":
    unittest.main()
