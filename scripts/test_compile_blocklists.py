import unittest
from compile_blocklists import ADS, EXCEPTION, PRO, TRACKING, compile_rules


class CompilerTests(unittest.TestCase):
    def test_scoped_rules_are_never_widened(self):
        adguard = """! Source name: AdGuard Base filter ad servers
||AdS.example^
||disabled.example^
||disabled.example^$badfilter
||cdn.example^$third-party
||cdn.example/path
@@||ok.ads.example^|
! Source name: EasyPrivacy tracking servers
||metrics.example^
"""
        domains, skipped = compile_rules("# Comment\nads.example\n", adguard)
        self.assertEqual(domains, {"ads.example": PRO | ADS, "ok.ads.example": EXCEPTION,
                                   "metrics.example": TRACKING})
        self.assertEqual(skipped["unsupported AdGuard"], 3)

    def test_invalid_inputs_and_conservative_exceptions(self):
        domains, _ = compile_rules("127.0.0.1\ncom\n-invalid.example", """@@|ok.example^|
@@||cdn-*.service.example^|
||*.bad.example^
""")
        self.assertEqual(domains, {"ok.example": EXCEPTION, "service.example": EXCEPTION})


if __name__ == "__main__":
    unittest.main()
