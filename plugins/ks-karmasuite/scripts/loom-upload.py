#!/usr/bin/env python3
"""Upload a local video to Loom's S3 upload slot (ks-karmasuite).

Loom uploads through Atlassian's MCP server go in three steps, and this
script is the middle one:

  1. the agent calls `createLoomObjectUpload` (Atlassian MCP); its result
     holds an S3 PUT URL and temporary STS credentials;
  2. the agent writes that result to a JSON file with its Write tool (in the
     ticket's gitignored workflow folder) and runs, as one line,
     `ks-loom-upload <video> --upload-json <that file>`; it reads the file,
     deletes it at once (even when the upload then fails), and PUTs the
     video, signed with AWS Signature V4 (service s3);
  3. the agent calls `publishLoomObject` with the completion payload this
     script prints, which returns the share URL.

Why not `curl --aws-sigv4`: the object key holds a timestamp with `:`
(`uploads/<id>/2026-12-03T08:41:42.968Z/<hash>.mp4`). S3's canonical URI
percent-encodes `:` as %3A; curl signs the raw path, so S3 answers 403
SignatureDoesNotMatch. Here every path byte except A-Z a-z 0-9 - _ . ~ and
`/` is percent-encoded, once, both in the request and in what is signed.

The credentials are never printed, and their file is deleted as soon as it
is read. The result's shape (seen 2026-12-03; Atlassian does not document
it) is {"data": {"putUrl", "putHeaders", "awsSigV4": {"region",
"accessKeyId", "secretAccessKey", "sessionToken"}, "completionPayload"}}.
It is read loosely (see find_upload) in case it shifts: the URL is the first
http(s) value that points at S3; the credentials are the values named
accessKeyId / secretAccessKey / sessionToken (any common spelling); the
headers it names (putHeaders: Content-Type) are sent and signed; a URL that
is already presigned is PUT as is.

Usage:
  ks-loom-upload <video file> --upload-json <file>   (the file is deleted)
  ks-loom-upload <video file> < upload.json
  ks-loom-upload --self-test

Prints one JSON object: {"status": <HTTP status>, "completionPayload": ...}
(the payload as found in the upload result; publishLoomObject takes its
keyPath and fileName; null when the result had none). Exits non-zero on any failure, with the reason
on stderr.
"""

import datetime
import hashlib
import hmac
import json
import os
import re
import sys
import urllib.error
import urllib.request
from urllib.parse import quote, urlsplit, parse_qsl

SAFE = "-_.~"  # unreserved characters besides alphanumerics; quote keeps those too


def enc(s, keep_slash):
    return quote(s, safe=SAFE + ("/" if keep_slash else ""))


def canonical_path(raw_path):
    # Decode any escapes the URL already has, then encode once, the way S3
    # does: so `:` and `%3A` in the given URL both end as %3A.
    from urllib.parse import unquote
    return enc(unquote(raw_path or "/"), keep_slash=True)


def canonical_query(query):
    pairs = parse_qsl(query, keep_blank_values=True)
    return "&".join(f"{enc(k, False)}={enc(v, False)}" for k, v in sorted(pairs))


def _hmac(key, msg):
    return hmac.new(key, msg.encode("utf-8"), hashlib.sha256).digest()


def sign(method, url, headers, payload_hash, access_key, secret_key, region,
         amz_date, service="s3"):
    """Return the headers to send (with Authorization) for a SigV4 request.

    `headers` must already hold every header to sign except host,
    x-amz-date and x-amz-content-sha256, which are added here.
    """
    parts = urlsplit(url)
    hdrs = {k.lower().strip(): " ".join(str(v).split()) for k, v in headers.items()}
    hdrs["host"] = parts.netloc
    hdrs["x-amz-date"] = amz_date
    hdrs["x-amz-content-sha256"] = payload_hash
    signed = ";".join(sorted(hdrs))
    canonical = "\n".join([
        method,
        canonical_path(parts.path),
        canonical_query(parts.query),
        "".join(f"{k}:{hdrs[k]}\n" for k in sorted(hdrs)),
        signed,
        payload_hash,
    ])
    day = amz_date[:8]
    scope = f"{day}/{region}/{service}/aws4_request"
    to_sign = "\n".join([
        "AWS4-HMAC-SHA256", amz_date, scope,
        hashlib.sha256(canonical.encode("utf-8")).hexdigest(),
    ])
    key = _hmac(_hmac(_hmac(_hmac(("AWS4" + secret_key).encode("utf-8"), day), region), service), "aws4_request")
    signature = hmac.new(key, to_sign.encode("utf-8"), hashlib.sha256).hexdigest()
    hdrs["authorization"] = (
        f"AWS4-HMAC-SHA256 Credential={access_key}/{scope}, "
        f"SignedHeaders={signed}, Signature={signature}"
    )
    return hdrs


# --- reading the upload result -------------------------------------------

KEY_NAMES = {
    "access": {"accesskeyid", "accesskey", "awsaccesskeyid"},
    "secret": {"secretaccesskey", "secretkey", "awssecretaccesskey"},
    "token": {"sessiontoken", "securitytoken", "awssessiontoken"},
    "region": {"region", "awsregion"},
    "headers": {"putheaders", "headers", "requiredheaders", "uploadheaders"},
    "completion": {"completionpayload"},
}


def _norm(k):
    return re.sub(r"[^a-z0-9]", "", str(k).lower())


def _walk(node):
    if isinstance(node, dict):
        for k, v in node.items():
            yield k, v
            yield from _walk(v)
    elif isinstance(node, list):
        for v in node:
            yield from _walk(v)


def _unwrap(data):
    # An MCP tool result may arrive as {"content": [{"type": "text", "text": "<json>"}]}.
    if isinstance(data, dict) and isinstance(data.get("content"), list):
        for item in data["content"]:
            if isinstance(item, dict) and isinstance(item.get("text"), str):
                try:
                    return _unwrap(json.loads(item["text"]))
                except ValueError:
                    pass
    return data


def find_upload(data):
    data = _unwrap(data)
    found = {"url": None}
    for k, v in _walk(data):
        n = _norm(k)
        if found["url"] is None and isinstance(v, str) and re.match(r"https?://", v) \
                and "amazonaws.com" in urlsplit(v).netloc:
            found["url"] = v
        for name, keys in KEY_NAMES.items():
            if n in keys and name not in found:
                if name == "headers" and not isinstance(v, dict):
                    continue
                if name not in ("headers", "completion") and not isinstance(v, str):
                    continue
                found[name] = v
    if not found["url"]:
        raise SystemExit("ks-loom-upload: no S3 URL (…amazonaws.com) in the upload result")
    return found


def region_of(url, given):
    if given:
        return given
    host = urlsplit(url).netloc
    m = re.search(r"s3[.-]([a-z]{2}-[a-z]+-\d)\.amazonaws\.com", host)
    if m:
        return m.group(1)
    raise SystemExit(f"ks-loom-upload: no region in the upload result or in the host {host}")


# --- the upload ------------------------------------------------------------

def file_sha256(path):
    h = hashlib.sha256()
    with open(path, "rb") as f:
        for chunk in iter(lambda: f.read(1 << 20), b""):
            h.update(chunk)
    return h.hexdigest()


def put(url, headers, path):
    # urllib, not http.client: it goes through HTTPS_PROXY, which Claude
    # Code's sandbox sets (direct connections can't even resolve the host).
    # The path is sent exactly as it was signed (`:` as %3A); urllib sets
    # Host to the same netloc, so the signed `host` header isn't repeated.
    parts = urlsplit(url)
    target = f"{parts.scheme}://{parts.netloc}{canonical_path(parts.path)}" + \
        (f"?{parts.query}" if parts.query else "")
    send = {k: v for k, v in headers.items() if k.lower() != "host"}
    send["Content-Length"] = str(os.path.getsize(path))
    with open(path, "rb") as f:
        req = urllib.request.Request(target, data=f, method="PUT", headers=send)
        try:
            with urllib.request.urlopen(req, timeout=600) as resp:
                return resp.status, resp.read().decode("utf-8", "replace")
        except urllib.error.HTTPError as e:
            return e.code, e.read().decode("utf-8", "replace")
        except urllib.error.URLError as e:
            raise SystemExit(f"ks-loom-upload: can't reach {parts.netloc}: {e.reason}")


def upload(path, data):
    if not os.path.isfile(path):
        raise SystemExit(f"ks-loom-upload: no such file: {path}")
    up = find_upload(data)
    url = up["url"]
    extra = {str(k): str(v) for k, v in (up.get("headers") or {}).items()}
    host = urlsplit(url).netloc
    presigned = "x-amz-signature" in {k.lower() for k, _ in parse_qsl(urlsplit(url).query)}
    if presigned:
        headers = {"host": host, **extra}
    else:
        for name in ("access", "secret"):
            if not up.get(name):
                raise SystemExit("ks-loom-upload: the upload result has no STS credentials and the URL is not presigned")
        if up.get("token"):
            extra["x-amz-security-token"] = up["token"]
        amz_date = datetime.datetime.now(datetime.timezone.utc).strftime("%Y%m%dT%H%M%SZ")
        headers = sign("PUT", url, extra, file_sha256(path), up["access"], up["secret"],
                       region_of(url, up.get("region")), amz_date)
    status, body = put(url, headers, path)
    if not 200 <= status < 300:
        code = re.search(r"<Code>([^<]+)</Code>", body)
        raise SystemExit(f"ks-loom-upload: S3 answered {status} {code.group(1) if code else body[:300]}")
    print(json.dumps({"status": status, "completionPayload": up.get("completion")}))


# --- self-test: AWS's published SigV4 examples for S3 ------------------------

def self_test():
    ak, sk = "AKIAIOSFODNN7EXAMPLE", "wJalrXUtnFEMI/K7MDENG/bPxRfiCYEXAMPLEKEY"
    # GET Object (docs: "Signature Calculations for the Authorization Header", Example: GET Object)
    h = sign("GET", "https://examplebucket.s3.amazonaws.com/test.txt", {"range": "bytes=0-9"},
             "e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855", ak, sk,
             "us-east-1", "20130524T000000Z")
    assert h["authorization"].endswith("Signature=f0e8bdb87c964420e857bd35b5d6ed310bd44f0170aba48dd91039c6036bdb41"), h["authorization"]
    # PUT Object, whose key needs encoding ($ -> %24), as Loom's `:` does
    h = sign("PUT", "https://examplebucket.s3.amazonaws.com/test$file.text",
             {"date": "Fri, 24 May 2013 00:00:00 GMT", "x-amz-storage-class": "REDUCED_REDUNDANCY"},
             "44ce7dd67c959e0d3524ffac1771dfbba87d2b6b4b4e99e42034a8b803f8b072", ak, sk,
             "us-east-1", "20130524T000000Z")
    assert h["authorization"].endswith("Signature=98ad721746da40c64f1a55b78f14c238d841ea1380cd77a1b5971af0ece108bd"), h["authorization"]
    # Loom's key shape: `:` signed and sent as %3A, an existing %3A not encoded twice
    assert canonical_path("/uploads/x/2026-12-03T08:41:42.968Z/a.mp4") == "/uploads/x/2026-12-03T08%3A41%3A42.968Z/a.mp4"
    assert canonical_path("/uploads/x/2026-12-03T08%3A41%3A42.968Z/a.mp4") == "/uploads/x/2026-12-03T08%3A41%3A42.968Z/a.mp4"
    # Reading a result, also when wrapped as MCP text content
    sample = {"upload": {"url": "https://b.s3.us-west-2.amazonaws.com/uploads/k.mp4",
                         "credentials": {"AccessKeyId": "A", "SecretAccessKey": "S", "SessionToken": "T"}},
              "completionPayload": {"id": "1"}}
    for d in (sample, {"content": [{"type": "text", "text": json.dumps(sample)}]}):
        f = find_upload(d)
        assert (f["url"], f["access"], f["secret"], f["token"], f["completion"]) == \
            ("https://b.s3.us-west-2.amazonaws.com/uploads/k.mp4", "A", "S", "T", {"id": "1"}), f
        assert region_of(f["url"], f.get("region")) == "us-west-2"
    # The real result (2026-12-03), secrets replaced
    real = {"data": {"uploadMethod": "s3", "instructions": "PUT the file bytes to `putUrl` ...",
        "fileName": "KAR-13587-review.mp4", "contentType": "video/mp4",
        "putUrl": "https://loom-media-production.s3.us-west-2.amazonaws.com/uploads/43789525/2026-12-03T08:41:42.968Z/dfe7261c770346aeb5530082e1e22e3c.mp4",
        "putMethod": "PUT", "putHeaders": {"Content-Type": "video/mp4"}, "expectedStatusCode": 200,
        "awsSigV4": {"service": "s3", "region": "us-west-2", "accessKeyId": "ASIAEXAMPLE",
                     "secretAccessKey": "SECRET", "sessionToken": "TOKEN"},
        "completionPayload": {"workspaceArn": "ari:cloud:loom:x:workspace/y",
            "keyPath": "2026-12-03T08:41:42.968Z/dfe7261c770346aeb5530082e1e22e3c.mp4",
            "fileName": "KAR-13587-review.mp4"}}}
    f = find_upload(real)
    assert f["url"] == real["data"]["putUrl"] and f["region"] == "us-west-2", f
    assert (f["access"], f["secret"], f["token"]) == ("ASIAEXAMPLE", "SECRET", "TOKEN"), f
    assert f["headers"] == {"Content-Type": "video/mp4"} and f["completion"]["keyPath"].endswith(".mp4"), f
    h = sign("PUT", f["url"], {**f["headers"], "x-amz-security-token": f["token"]}, "0" * 64,
             f["access"], f["secret"], f["region"], "20261203T084142Z")
    assert "SignedHeaders=content-type;host;x-amz-content-sha256;x-amz-date;x-amz-security-token," in h["authorization"], h
    print("ks-loom-upload self-test: ok")


def main(argv):
    if argv[1:] == ["--self-test"]:
        return self_test()
    usage = "usage: ks-loom-upload <video file> --upload-json <createLoomObjectUpload result file>"
    if len(argv) == 4 and argv[2] == "--upload-json":
        try:
            with open(argv[3]) as f:
                raw = f.read()
        except OSError as e:
            raise SystemExit(f"ks-loom-upload: can't read {argv[3]}: {e.strerror}")
        finally:
            try:
                os.remove(argv[3])  # it holds the STS credentials
            except OSError:
                pass
    elif len(argv) == 2 and not argv[1].startswith("-"):
        raw = sys.stdin.read()
    else:
        raise SystemExit(usage)
    try:
        data = json.loads(raw)
    except ValueError:
        raise SystemExit("ks-loom-upload: the upload result is not JSON (createLoomObjectUpload's result, as returned)")
    upload(argv[1], data)


if __name__ == "__main__":
    main(sys.argv)
