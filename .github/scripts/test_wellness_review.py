"""Local checks. Deliberately replace all remote operations before loading the submission script."""
import contextlib
import io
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
    env = dict(ASC_KEY_ID="", ASC_ISSUER_ID="", ASC_KEY_P8="")
    with patch.dict(sys.modules, submit_review=stub), patch.dict(os.environ, env), \
            patch("time.sleep"), contextlib.redirect_stdout(io.StringIO()):
        try:
            runpy.run_path(".github/scripts/" + script + "_wellness.py")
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
    build = {"other":"1229", "already":"1243"}.get(scenario, "1242")
    new_items = []

    def respond(method, path, body):
        nonlocal state, build
        p = path.split("?")[0]
        version = data("ver", versionString="1.4.416", appStoreState=state, releaseType=mode)
        item = {"relationships":{"appStoreVersion":{"data":{"id":"another" if scenario=="wrong" else "ver"}}}}
        if p == "/builds":
            return [data("1243", version="1243", processingState="VALID", expired=scenario=="expired")]
        if p == "/builds/1243/buildBetaDetail":
            return data("detail", internalBuildState="PROCESSING" if scenario=="processing" else "IN_BETA_TESTING", externalBuildState="READY_FOR_BETA_SUBMISSION")
        if p == "/builds/1243/preReleaseVersion":
            return data("release", version="1.4.416")
        if p == "/apps/6839025082/appStoreVersions":
            return [version]
        if p == "/appStoreVersions/ver/build":
            return data(build, version=build)
        if p == "/appStoreVersions/ver/appStoreVersionLocalizations":
            return [data("loc",locale="en-US",whatsNew="Earlier change.")]
        if p == "/appStoreVersionLocalizations/loc":
            assert method=="PATCH" and build=="1243" and state=="DEVELOPER_REJECTED"
            text = body["attributes"]["whatsNew"]
            assert "Vision Board" in text and text.endswith("Earlier change.")
            return data("loc",whatsNew=text)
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
            if method=="GET" and state=="DEVELOPER_REJECTED":
                raise AssertionError("withdrawn resource is gone")
            return data("old", state="IN_REVIEW" if scenario=="race" else state)
        if p == "/reviewSubmissions/new/items":
            return new_items
        if p == "/reviewSubmissionItems":
            new_items.append(item)
            return item
        if p == "/reviewSubmissions/new":
            assert build=="1243" and body["attributes"] == {"submitted":True}
            state = waiting
            return data("new", state=state)
        raise AssertionError((method,p))

    return execute("review",respond)


class Check(unittest.TestCase):
    def test_review(self):
        for case in ["processing","automatic","other","wrong","race","expired","active","already","ok"]:
            with self.subTest(case=case):
                calls, ok=review(case)
                self.assertEqual(ok, case in ["already","ok"])
                self.assertEqual(len(calls),6 if case=="ok" else 0)

if __name__=="__main__":
    unittest.main()
