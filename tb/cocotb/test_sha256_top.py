"""cocotb verification of sha256_file_integrity_top (simulation only).

Independent reference: Python hashlib. Nothing is computed from DUT internals.
A background monitor checks on every clock:
  * done is never high for two consecutive cycles
  * done is only asserted while busy
  * busy falls exactly one cycle after done
  * TDATA beats are never accepted (TREADY) outside a transaction
"""
import hashlib
import os
import random

import cocotb
from cocotb.clock import Clock
from cocotb.triggers import ReadOnly, RisingEdge, Timer

LEN_W = int(os.environ.get("LEN_W", "32"))
MAXLEN_BYTES = (1 << LEN_W) - 1
# A build with a tiny LEN_W exists only to exercise the overflow path; tests
# that need messages longer than that limit are skipped in such a build.
SMALL_LEN = LEN_W <= 12


class Env:
    def __init__(self, dut, seed=1):
        self.dut = dut
        self.rng = random.Random(seed)
        self.done_count = 0
        self.monitor_errors = []

    async def setup(self):
        d = self.dut
        cocotb.start_soon(Clock(d.clk, 10, unit="ns").start())
        d.rst.value = 1
        d.start.value = 0
        d.ref_digest.value = 0
        d.s_axis_tvalid.value = 0
        d.s_axis_tkeep.value = 0
        d.s_axis_tlast.value = 0
        d.s_axis_tdata.value = 0
        for _ in range(5):
            await RisingEdge(d.clk)
        d.rst.value = 0
        await RisingEdge(d.clk)
        cocotb.start_soon(self.monitor())

    async def monitor(self):
        d = self.dut
        prev_done = 0
        while True:
            await RisingEdge(d.clk)
            await ReadOnly()
            if int(d.rst.value):
                prev_done = 0
                continue
            done, busy = int(d.done.value), int(d.busy.value)
            if done and prev_done:
                self.monitor_errors.append("done wider than 1 cycle")
            if done and not busy:
                self.monitor_errors.append("done while not busy")
            if prev_done and busy:
                self.monitor_errors.append("busy still high after done")
            if int(d.s_axis_tready.value) and not busy:
                self.monitor_errors.append("tready outside a transaction")
            self.done_count += done
            prev_done = done

    async def reset(self, cycles=3):
        d = self.dut
        d.rst.value = 1
        d.s_axis_tvalid.value = 0
        d.start.value = 0
        for _ in range(cycles):
            await RisingEdge(d.clk)
        d.rst.value = 0
        await RisingEdge(d.clk)

    async def start(self, ref_hex):
        d = self.dut
        d.ref_digest.value = int(ref_hex, 16)
        d.start.value = 1
        await RisingEdge(d.clk)
        d.start.value = 0

    async def send(self, beats, bubble=0.25):
        """beats: list of (byte, keep, last). Returns when all are accepted."""
        d = self.dut
        for byte, keep, last in beats:
            while self.rng.random() < bubble:
                d.s_axis_tvalid.value = 0
                await RisingEdge(d.clk)
            d.s_axis_tdata.value = byte
            d.s_axis_tkeep.value = keep
            d.s_axis_tlast.value = last
            d.s_axis_tvalid.value = 1
            while True:
                await RisingEdge(d.clk)
                if int(d.s_axis_tready.value):   # sampled value at this edge
                    break
            d.s_axis_tvalid.value = 0
            d.s_axis_tlast.value = 0

    @staticmethod
    def beats_for(msg: bytes):
        if not msg:
            return [(0, 0, 1)]                        # empty file
        return [(b, 1, int(i == len(msg) - 1)) for i, b in enumerate(msg)]

    async def wait_done(self, limit=2_000_000):
        d = self.dut
        for _ in range(limit):
            await RisingEdge(d.clk)
            if int(d.done.value):
                return
        raise AssertionError("timeout waiting for done")

    async def run(self, msg: bytes, ref: bytes = None, bubble=0.25):
        ref_hex = hashlib.sha256(ref if ref is not None else msg).hexdigest()
        while int(self.dut.busy.value):
            await RisingEdge(self.dut.clk)
        before = self.done_count
        await self.start(ref_hex)
        await self.send(self.beats_for(msg), bubble)
        await self.wait_done()
        digest = f"{int(self.dut.digest.value):064x}"
        match = int(self.dut.match.value)
        err = int(self.dut.error.value)
        await RisingEdge(self.dut.clk)
        await ReadOnly()
        assert self.done_count == before + 1, "expected exactly one done pulse"
        await RisingEdge(self.dut.clk)
        return digest, match, err

    def check_monitor(self):
        assert not self.monitor_errors, self.monitor_errors[:5]


async def make_env(dut, seed=1):
    env = Env(dut, seed)
    await env.setup()
    return env


@cocotb.test()
async def test_nist_vectors(dut):
    """FIPS 180-2 / NIST CAVP example messages."""
    env = await make_env(dut)
    known = {
        b"": "e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855",
        b"abc": "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad",
        b"abcdbcdecdefdefgefghfghighijhijkijkljklmklmnlmnomnopnopq":
            "248d6a61d20638b8e5c026930c3e6039a33ce45964ff2167f6ecedd419db06c1",
        b"abcdefghbcdefghicdefghijdefghijkefghijklfghijklmghijklmn"
        b"hijklmnoijklmnopjklmnopqklmnopqrlmnopqrsmnopqrstnopqrstu":
            "cf5b16a778af8380036ce59e7b0492370b249b11e8f07a51afac45037afee9d1",
    }
    for msg, ref in known.items():
        digest, match, err = await env.run(msg)
        assert digest == ref, (msg[:10], digest)
        assert match == 1 and err == 0
    env.check_monitor()


@cocotb.test(skip=SMALL_LEN)
async def test_padding_boundaries(dut):
    """Every length where 0x80 or the length field crosses a block boundary."""
    env = await make_env(dut, 2)
    for n in [0, 1, 2, 3, 4, 54, 55, 56, 57, 62, 63, 64, 65, 100, 118, 119, 120, 121,
              127, 128, 129, 183, 184, 191, 192, 255, 256, 257, 1000, 1024]:
        msg = bytes(env.rng.getrandbits(8) for _ in range(n))
        digest, match, err = await env.run(msg)
        assert digest == hashlib.sha256(msg).hexdigest(), f"len {n}"
        assert match == 1 and err == 0, f"len {n}"
    env.check_monitor()


@cocotb.test(skip=SMALL_LEN)
async def test_spec_case_and_tamper(dut):
    """Acceptance test: 256-byte file match, one flipped byte mismatch, back-to-back."""
    env = await make_env(dut, 3)
    good = bytes(range(256))
    for idx in [0, 100, 255]:
        bad = bytearray(good)
        bad[idx] ^= 0x01
        d1, m1, e1 = await env.run(good)
        d2, m2, e2 = await env.run(bytes(bad), ref=good)
        assert d1 == "40aff2e9d2d8922e47afd4648e6967497158785fbd1da870e7110266bf944880"
        assert m1 == 1 and e1 == 0
        assert d2 == hashlib.sha256(bytes(bad)).hexdigest()
        assert m2 == 0 and e2 == 0, f"tamper at {idx} not detected"
    env.check_monitor()


@cocotb.test(skip=SMALL_LEN)
async def test_random_regression(dut):
    """Random lengths/contents with heavy TVALID bubbles."""
    env = await make_env(dut, int(os.environ.get("SEED", "7")))
    for _ in range(int(os.environ.get("NRAND", "60"))):
        n = env.rng.choice([env.rng.randrange(0, 130), env.rng.randrange(0, 1500)])
        msg = bytes(env.rng.getrandbits(8) for _ in range(n))
        digest, match, err = await env.run(msg, bubble=env.rng.choice([0.0, 0.3, 0.8]))
        assert digest == hashlib.sha256(msg).hexdigest(), f"len {n}"
        assert match == 1 and err == 0
    env.check_monitor()


@cocotb.test(skip=SMALL_LEN)
async def test_large_file(dut):
    """64 KiB file, continuous stream (exercises ping-pong overlap)."""
    env = await make_env(dut, 4)
    msg = bytes(env.rng.getrandbits(8) for _ in range(65536))
    digest, match, err = await env.run(msg, bubble=0.0)
    assert digest == hashlib.sha256(msg).hexdigest() and match == 1 and err == 0
    env.check_monitor()


@cocotb.test(skip=SMALL_LEN)
async def test_reset_idle_and_mid_transaction(dut):
    """Reset while idle, while streaming and while the core is compressing."""
    env = await make_env(dut, 5)
    msg = bytes(env.rng.getrandbits(8) for _ in range(300))
    await env.reset()                                   # reset during idle
    d, m, e = await env.run(msg)
    assert d == hashlib.sha256(msg).hexdigest() and m == 1
    # reset in the middle of streaming
    await env.start(hashlib.sha256(msg).hexdigest())
    await env.send(env.beats_for(msg)[:130], bubble=0.0)
    await env.reset()
    assert int(dut.busy.value) == 0 and int(dut.s_axis_tready.value) == 0
    # reset while the core compresses the last block (stream all, then reset)
    await env.start(hashlib.sha256(msg).hexdigest())
    await env.send(env.beats_for(msg), bubble=0.0)
    for _ in range(20):
        await RisingEdge(dut.clk)
    assert int(dut.done.value) == 0
    await env.reset()
    # the next transaction must be completely clean
    for n in (0, 55, 64, 300):
        x = bytes(env.rng.getrandbits(8) for _ in range(n))
        d, m, e = await env.run(x)
        assert d == hashlib.sha256(x).hexdigest() and m == 1 and e == 0
    env.check_monitor()


@cocotb.test()
async def test_protocol_errors(dut):
    """Illegal TKEEP=0 beat, start while busy, data before start."""
    env = await make_env(dut, 6)
    msg = b"integrity" * 20
    # 1) TKEEP=0 without TLAST in the middle: beat dropped, error[0] set
    ref = hashlib.sha256(msg).hexdigest()
    await env.start(ref)
    beats = env.beats_for(msg)
    beats.insert(50, (0xEE, 0, 0))
    await env.send(beats)
    await env.wait_done()
    assert int(dut.error.value) & 0b001, "illegal keep not flagged"
    assert f"{int(dut.digest.value):064x}" == ref, "dropped beat must not enter the hash"
    await RisingEdge(dut.clk)
    # 2) start while busy: ignored, error[2] set, original transaction unaffected
    await env.start(ref)
    await env.send(env.beats_for(msg)[:10], bubble=0.0)
    await env.start("00" * 32)                          # second start while busy
    await env.send(env.beats_for(msg)[10:], bubble=0.0)
    await env.wait_done()
    assert int(dut.error.value) & 0b100, "start while busy not flagged"
    assert int(dut.match.value) == 1, "busy start must not overwrite the reference"
    await RisingEdge(dut.clk)
    # 3) data presented before start must be back-pressured (TREADY = 0)
    dut.s_axis_tdata.value = msg[0]
    dut.s_axis_tkeep.value = 1
    dut.s_axis_tvalid.value = 1
    for _ in range(10):
        await RisingEdge(dut.clk)
        assert int(dut.s_axis_tready.value) == 0
    dut.s_axis_tvalid.value = 0
    d, m, e = await env.run(msg)
    assert d == ref and m == 1 and e == 0, "error flags must clear on the next start"
    env.check_monitor()


@cocotb.test(skip=(LEN_W > 12))
async def test_length_limit(dut):
    """Built with a small LEN_W: bytes beyond 2^LEN_W-1 are dropped and flagged."""
    env = await make_env(dut, 8)
    msg = bytes(env.rng.getrandbits(8) for _ in range(MAXLEN_BYTES))
    d, m, e = await env.run(msg)                       # exactly at the limit: OK
    assert d == hashlib.sha256(msg).hexdigest() and m == 1 and e == 0
    over = msg + b"\x11\x22"
    d, m, e = await env.run(over, ref=msg)             # 2 bytes over the limit
    assert e & 0b010, "length overflow not flagged"
    assert d == hashlib.sha256(msg).hexdigest(), "overflow bytes must be dropped"
    env.check_monitor()
