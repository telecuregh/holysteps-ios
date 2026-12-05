#!/usr/bin/env python3
"""Adds or updates App Store Spanish listings (es-MX, which the US store also searches, and es-ES) from
.github/store/es.json: app name and subtitle on the editable App Info, and description, keywords, promotional
text and URLs on the version being prepared. Env: ASC_KEY_ID, ASC_ISSUER_ID, ASC_KEY_P8, LOCALES (default es-MX,es-ES)."""
import os, sys, json
sys.path.insert(0, os.path.dirname(__file__))
from submit_review import make_jwt, api

def main():
    tok = make_jwt(os.environ["ASC_KEY_ID"], os.environ["ASC_ISSUER_ID"], os.environ["ASC_KEY_P8"])
    data = json.load(open(".github/store/es.json", encoding="utf-8"))
    locales = [l.strip() for l in os.environ.get("LOCALES", "es-MX,es-ES").split(",") if l.strip()]
    app = api("GET", "/apps?filter[bundleId]=com.holysteps.app", tok)["data"][0]
    app_id = app["id"]
    infos = api("GET", f"/apps/{app_id}/appInfos", tok)["data"]
    live = ("READY_FOR_DISTRIBUTION", "READY_FOR_SALE", "REPLACED_WITH_NEW_INFO")
    info = next((i for i in infos if i["attributes"].get("appStoreState", i["attributes"].get("state")) not in live), infos[0])
    vers = api("GET", f"/apps/{app_id}/appStoreVersions?filter[platform]=IOS&limit=10", tok)["data"]
    ver = next(v for v in vers if v["attributes"]["appStoreState"] not in ("READY_FOR_SALE", "REPLACED_WITH_NEW_VERSION", "REMOVED_FROM_SALE"))
    print("appInfo", info["id"], "version", ver["attributes"]["versionString"], ver["attributes"]["appStoreState"])
    for loc in locales:
        # App Info: name, subtitle
        ex = [x for x in api("GET", f"/appInfos/{info['id']}/appInfoLocalizations?limit=50", tok)["data"] if x["attributes"]["locale"] == loc]
        attrs = {"name": data["name"], "subtitle": data["subtitle"], "privacyPolicyUrl": "https://holysteps.org/privacy"}
        if ex:
            api("PATCH", f"/appInfoLocalizations/{ex[0]['id']}", tok, {"data": {"type": "appInfoLocalizations", "id": ex[0]["id"], "attributes": attrs}})
        else:
            api("POST", "/appInfoLocalizations", tok, {"data": {"type": "appInfoLocalizations", "attributes": {"locale": loc, **attrs},
                "relationships": {"appInfo": {"data": {"type": "appInfos", "id": info["id"]}}}}})
        print(loc, "app info done")
        # Version: description, keywords, promo, URLs
        ex = [x for x in api("GET", f"/appStoreVersions/{ver['id']}/appStoreVersionLocalizations?limit=50", tok)["data"] if x["attributes"]["locale"] == loc]
        attrs = {k: data[k] for k in ("description", "keywords", "promotionalText", "supportUrl", "marketingUrl")}
        if ex:
            api("PATCH", f"/appStoreVersionLocalizations/{ex[0]['id']}", tok, {"data": {"type": "appStoreVersionLocalizations", "id": ex[0]["id"], "attributes": attrs}})
        else:
            api("POST", "/appStoreVersionLocalizations", tok, {"data": {"type": "appStoreVersionLocalizations", "attributes": {"locale": loc, **attrs},
                "relationships": {"appStoreVersion": {"data": {"type": "appStoreVersions", "id": ver["id"]}}}}})
        print(loc, "version listing done")

if __name__ == "__main__":
    main()
