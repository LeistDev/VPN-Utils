"""Test suite for happ_decrypt.

Run from the project root:

    python -m unittest discover -s tests -v
    # or
    python -m pytest tests -q
"""

import base64
import json
import subprocess
import sys
import threading
import unittest
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
sys.path.insert(0, str(ROOT))

import happ_decrypt as hd  # noqa: E402
import keys  # noqa: E402


class PrimitiveTests(unittest.TestCase):
    def test_aes_gcm_nist_case1(self):
        key, iv = bytes(16), bytes(12)
        tag = bytes.fromhex("58e2fccefa7e3061367f1d57a4e7455a")
        self.assertEqual(hd.aes_gcm_decrypt(key, iv, b"", tag), b"")

    def test_aes_gcm_nist_case2(self):
        key, iv = bytes(16), bytes(12)
        ct = bytes.fromhex("0388dace60b6a392f328c2b971b2fe78")
        tag = bytes.fromhex("ab6e47d42cec13bdf53a67b21257bddf")
        self.assertEqual(hd.aes_gcm_decrypt(key, iv, ct, tag), bytes(16))

    def test_chacha20_poly1305_rfc8439(self):
        key = bytes.fromhex(
            "808182838485868788898a8b8c8d8e8f909192939495969798999a9b9c9d9e9f"
        )
        nonce = bytes.fromhex("070000004041424344454647")
        aad = bytes.fromhex("50515253c0c1c2c3c4c5c6c7")
        ct = bytes.fromhex(
            "d31a8d34648e60db7b86afbc53ef7ec2a4aded51296e08fea9e2b5a736ee62d6"
            "3dbea45e8ca9671282fafb69da92728b1a71de0a9e060b2905d6a5b67ecd3b36"
            "92ddbd7f2d778b8c9803aee328091b58fab324e4fad675945585808b4831d7bc"
            "3ff4def08e4b7a9de576d26586cec64b6116"
        )
        tag = bytes.fromhex("1ae10b594f09e26a7e902ecbd0600691")
        plain = hd.chacha_decrypt(key, nonce, ct + tag, aad)
        self.assertTrue(plain.startswith(b"Ladies and Gentlemen"))
        self.assertTrue(plain.endswith(b"sunscreen would be it."))

    def test_key_tables_load(self):
        self.assertEqual(len(keys.PKCS1_KEYS), 4)
        self.assertGreaterEqual(len(keys.CRYPT5_KEYS), 30)
        self.assertEqual(set(keys.V2_KEYS), {"crypt3", "crypt4", "key3"})
        for key_id, hex_key in keys.AES_GCM_KEYS.items():
            self.assertEqual(len(bytes.fromhex(hex_key)), 16, key_id)


class LinkTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.vectors = json.loads(
            (ROOT / "tests" / "vectors.json").read_text(encoding="utf-8")
        )

    def test_reference_vectors(self):
        for vector in self.vectors:
            with self.subTest(mode=vector["mode"]):
                self.assertEqual(hd.decrypt_link(vector["link"]), vector["plain"])

    def test_wrappers(self):
        self.assertEqual(
            hd.resolve_link("happ://add/https%3A%2F%2Fexample.com%2Fsub"),
            "https://example.com/sub",
        )
        self.assertEqual(
            hd.resolve_link("v2raytun://import/https%3A%2F%2Fexample.com%2Fsub"),
            "https://example.com/sub",
        )
        embedded = "https://x.tld/r?to=happ%3A%2F%2Fcrypt4%2FAAAA"
        self.assertTrue(hd.resolve_link(embedded).startswith("happ://crypt4/"))

    def test_classify(self):
        self.assertEqual(hd.classify_link("happ://crypt5/abcd")[:2], ("happ", "crypt5"))
        self.assertEqual(hd.classify_link("happ://crypt/abcd")[:2], ("happ", "crypt"))
        self.assertEqual(hd.classify_link("https://example.com")[0], "plain")

    def test_unknown_marker_raises(self):
        with self.assertRaises(hd.HappError):
            hd.decrypt_link("happ://crypt5/AAAA")


class FetchTests(unittest.TestCase):
    PLAIN = (
        "vless://11111111-2222-3333-4444-555555555555@example.com:443"
        "?type=tcp#test-node"
    )

    @classmethod
    def setUpClass(cls):
        key = bytes.fromhex(keys.AES_GCM_KEYS["key02"])
        blob = hd.AESGCM(key).encrypt(hd.AES_GCM_IV, cls.PLAIN.encode(), None)
        cls.ct, cls.tag = blob[:-16], blob[-16:]
        cls.server = ThreadingHTTPServer(("127.0.0.1", 0), cls._handler())
        cls.thread = threading.Thread(target=cls.server.serve_forever, daemon=True)
        cls.thread.start()

    @classmethod
    def tearDownClass(cls):
        cls.server.shutdown()

    @classmethod
    def _handler(cls):
        class Handler(BaseHTTPRequestHandler):
            def do_GET(self):
                if self.path.startswith("/sub"):
                    body = base64.b64encode(cls.ct)
                    self.send_response(200)
                    self.send_header("Encrypt-Tag", base64.b64encode(cls.tag).decode())
                else:
                    body = cls.PLAIN.encode()
                    self.send_response(200)
                self.send_header("Content-Length", str(len(body)))
                self.end_headers()
                self.wfile.write(body)

            def log_message(self, *args):
                pass

        return Handler

    def test_encrypted_body(self):
        port = self.server.server_address[1]
        text, encrypted = hd.fetch_subscription(f"http://127.0.0.1:{port}/sub?key=key02")
        self.assertTrue(encrypted)
        self.assertEqual(text, self.PLAIN)

    def test_plain_body(self):
        port = self.server.server_address[1]
        text, encrypted = hd.fetch_subscription(f"http://127.0.0.1:{port}/plain")
        self.assertFalse(encrypted)
        self.assertEqual(text, self.PLAIN)


if __name__ == "__main__":
    unittest.main(verbosity=2)