import copy
import unittest

from compare import compare, spike_trace, Mismatch

FIXTURE = """warning: no tohost symbol
core   0: 3 0x00000000 (0x00500093) x1  0x00000005
core   0: 3 0x00000004 (0x00102023) mem 0x0000f000 0x00000001
core   0: 3 0x00000008 (0x0000006f)
"""


class CompareTests(unittest.TestCase):
    def test_exact_sequence_and_next_pc(self):
        reference = spike_trace(FIXTURE)
        actual = copy.deepcopy(reference[:-1])
        self.assertEqual(compare(actual, reference), 2)
        actual[0]["next_pc"] = 8
        with self.assertRaisesRegex(Mismatch, "instruction=0.*field=next_pc"):
            compare(actual, reference)

    def test_missing_or_extra_instruction_rejected(self):
        reference = spike_trace(FIXTURE)
        with self.assertRaisesRegex(Mismatch, "Trace length"):
            compare(reference, reference)

    def test_nonpass_terminal_rejected(self):
        reference = spike_trace(FIXTURE.replace("mem 0x0000f000 0x00000001", "mem 0x0000f000 0x00000002"))
        with self.assertRaisesRegex(Mismatch, "PASS store"):
            compare(reference[:-1], reference)

    def test_unsigned_load_and_byte_store(self):
        trace = spike_trace("core   0: 3 0x00000000 (0x00004083) x1  0x000000ff mem 0x00008000\n"
                            "core   0: 3 0x00000004 (0x00100023) mem 0x00008001 0xff\n")
        self.assertEqual((trace[0]["rd_value"], trace[0]["mem_kind"], trace[0]["mem_size"]), (255, 1, 1))
        self.assertEqual((trace[1]["mem_value"], trace[1]["mem_kind"], trace[1]["mem_size"]), (255, 2, 1))

    def test_other_privilege_and_bad_store_format_rejected(self):
        with self.assertRaises(Mismatch):
            spike_trace(FIXTURE.replace("0: 3", "0: 1"))
        with self.assertRaises(Mismatch):
            spike_trace(FIXTURE.replace("mem 0x0000f000 0x00000001", "mem 0x0000f000 0x01"))


if __name__ == "__main__":
    unittest.main()
