#!/usr/bin/env python3
"""Audit or revoke one stale CI-created Apple Development certificate.

Xcode automatic signing creates an ephemeral certificate on a hosted runner. If the
account is at its certificate cap, a new signed archive cannot be created. This helper
will never revoke a personal certificate: the only eligible name is Apple's
"Apple Development: Created via API". Deletion requires APPLY=yes and the exact
confirmation phrase below.
"""
import base64
import json
import os
import sys
import time
import urllib.error
import urllib.request


BASE = "https://api.appstoreconnect.apple.com/v1"
CI_CERTIFICATE_NAME = "Apple Development: Created via API"
CONFIRMATION = "REVOKE OLDEST CI DEVELOPMENT CERTIFICATE"
DEVELOPMENT_TYPES = {"DEVELOPMENT", "IOS_DEVELOPMENT"}


def choose_oldest_ci_certificate(certificates):
    eligible = [
        certificate
        for certificate in certificates
        if certificate.get("attributes", {}).get("certificateType") in DEVELOPMENT_TYPES
        and certificate.get("attributes", {}).get("name") == CI_CERTIFICATE_NAME
    ]
    return min(
        eligible,
        key=lambda item: (
            item.get("attributes", {}).get("expirationDate", ""),
            item.get("id", ""),
        ),
        default=None,
    )


def b64url(data):
    return base64.urlsafe_b64encode(data).rstrip(b"=").decode()


def make_token(key_id, issuer_id, key_path):
    from cryptography.hazmat.primitives import hashes, serialization
    from cryptography.hazmat.primitives.asymmetric import ec
    from cryptography.hazmat.primitives.asymmetric.utils import decode_dss_signature

    with open(key_path, "rb") as key_file:
        private_key = serialization.load_pem_private_key(key_file.read(), password=None)
    now = int(time.time())
    header = b64url(json.dumps({"alg": "ES256", "kid": key_id, "typ": "JWT"}).encode())
    payload = b64url(
        json.dumps(
            {
                "iss": issuer_id,
                "iat": now,
                "exp": now + 1200,
                "aud": "appstoreconnect-v1",
            }
        ).encode()
    )
    message = f"{header}.{payload}".encode()
    r, s = decode_dss_signature(private_key.sign(message, ec.ECDSA(hashes.SHA256())))
    return f"{header}.{payload}.{b64url(r.to_bytes(32, 'big') + s.to_bytes(32, 'big'))}"


def api_get(path, token):
    request = urllib.request.Request(
        f"{BASE}/{path}", headers={"Authorization": f"Bearer {token}"}
    )
    with urllib.request.urlopen(request) as response:
        return json.loads(response.read())


def api_delete(path, token):
    request = urllib.request.Request(
        f"{BASE}/{path}",
        method="DELETE",
        headers={"Authorization": f"Bearer {token}"},
    )
    with urllib.request.urlopen(request) as response:
        return response.status


def main():
    apply = os.environ.get("APPLY_CERT_REVOKE", "no").strip().lower() in {
        "yes",
        "true",
        "1",
    }
    if apply and os.environ.get("CERT_REVOKE_CONFIRMATION", "") != CONFIRMATION:
        sys.exit(f"Certificate deletion requires exact confirmation: {CONFIRMATION}")

    key_path = os.path.join(os.environ["RUNNER_TEMP"], "AuthKey.p8")
    token = make_token(os.environ["ASC_KEY_ID"], os.environ["ASC_ISSUER_ID"], key_path)
    certificates = api_get("certificates?limit=200", token).get("data", [])
    development = [
        certificate
        for certificate in certificates
        if certificate.get("attributes", {}).get("certificateType") in DEVELOPMENT_TYPES
    ]
    for certificate in development:
        attrs = certificate.get("attributes", {})
        print(
            f"  id={certificate.get('id')} type={attrs.get('certificateType')} "
            f"name={attrs.get('name')!r} expires={attrs.get('expirationDate')}"
        )
    print(f"Development certificates on account: {len(development)}")

    # This account currently reports the Xcode cap at ten. A lower explicit value can
    # be supplied if Apple returns a stricter cap for the team in the future.
    certificate_limit = int(os.environ.get("DEVELOPMENT_CERTIFICATE_LIMIT", "10"))
    if len(development) < certificate_limit:
        print("Under the configured certificate limit; nothing to revoke.")
        return

    oldest = choose_oldest_ci_certificate(development)
    if not oldest:
        sys.exit(
            "Certificate limit reached, but no CI-created Apple Development certificate "
            "is eligible. Refusing to revoke a personal certificate."
        )
    attrs = oldest["attributes"]
    print(
        f"Eligible oldest CI certificate: id={oldest['id']} "
        f"expires={attrs.get('expirationDate')} name={attrs.get('name')!r}"
    )
    if not apply:
        sys.exit(
            "Certificate limit reached. Audit only: no certificate was revoked. "
            f"Re-run with APPLY_CERT_REVOKE=yes and confirmation {CONFIRMATION!r}."
        )

    try:
        status = api_delete(f"certificates/{oldest['id']}", token)
    except urllib.error.HTTPError as error:
        sys.exit(f"Apple rejected CI certificate revocation with HTTP {error.code}")
    if status not in {200, 204}:
        sys.exit(f"Unexpected certificate revocation status: HTTP {status}")
    print(
        f"Revoked stale CI-created development certificate {oldest['id']}. "
        "No personal certificate was touched."
    )


if __name__ == "__main__":
    main()
