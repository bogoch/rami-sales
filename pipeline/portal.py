"""Access to the Cerberus price-transparency portal (FTPS) used by Rami Levy."""
from __future__ import annotations

import gzip
import io
import re
import threading
import time
import zipfile
from dataclasses import dataclass
from ftplib import FTP_TLS

HOST = "url.retail.publishedprices.co.il"
USER = "RamiLevi"
CHAIN_ID = "7290058140886"

# PriceFull7290058140886-001-023-20261013-001009.gz
FILE_RE = re.compile(
    r"^(?P<kind>PriceFull|PromoFull|Price|Promo|Stores)(?P<chain>\d+)-(?:(?P<sub>\d+)-)?(?P<store>\d+)-(?P<ts>\d{8}-?\d{4,6})"
    # only real data files: on 2026-12-19 the portal also served "<name>.gz.locked" files whose content starts
    # with b"RNSMWARE" (not gzip, not XML), so anything with another extension is ignored
    r"(?:\.(?:gz|zip|xml))?$",
    re.I,
)


@dataclass(frozen=True)
class RemoteFile:
    name: str
    kind: str  # pricefull / promofull / stores / price / promo
    store: str  # store id without leading zeros ("23"); "0" for Stores
    ts: str  # sortable timestamp string
    size: int


def connect(timeout: int = 120) -> FTP_TLS:
    ftp = FTP_TLS(HOST, USER, "", timeout=timeout)
    ftp.trust_server_pasv_ipv4_address = True
    ftp.prot_p()
    return ftp


def list_files(tries: int = 5, wait: float = 10) -> list[RemoteFile]:
    """List the portal, retrying transient failures (DNS hiccups and dropped connections happen on CI)."""
    for attempt in range(tries):
        try:
            return _list_files()
        except Exception as e:  # noqa: BLE001
            if attempt == tries - 1:
                raise
            print(f"  listing failed ({e!r}), retry {attempt + 1}/{tries - 1}")
            time.sleep(wait * (attempt + 1))
    raise AssertionError("unreachable")


def _list_files() -> list[RemoteFile]:
    ftp = connect()
    try:
        try:
            raw = [(n, int(f.get("size") or 0)) for n, f in ftp.mlsd() if f.get("type") == "file"]
        except Exception:  # noqa: BLE001 - server without MLSD
            raw = [(n, 0) for n in ftp.nlst()]
    finally:
        try:
            ftp.quit()
        except Exception:  # noqa: BLE001
            ftp.close()
    out = []
    odd = []
    for name, size in raw:
        m = FILE_RE.match(name)
        if not m:
            if name[:4] in ("Pric", "Prom", "Stor"):
                odd.append(name)
            continue
        out.append(
            RemoteFile(
                name=name,
                kind=m["kind"].lower(),
                store=str(int(m["store"])),
                ts=m["ts"].replace("-", "").ljust(14, "0"),
                size=size,
            )
        )
    if odd:
        print(f"WARNING: ignored {len(odd)} files with unexpected names, e.g. {odd[:3]}")
    return out


def latest_by_store(files: list[RemoteFile], kind: str) -> dict[str, RemoteFile]:
    best: dict[str, RemoteFile] = {}
    for f in files:
        if f.kind != kind:
            continue
        cur = best.get(f.store)
        if cur is None or f.ts > cur.ts:
            best[f.store] = f
    return best


# Real files are far smaller (a store's PriceFull XML is tens of MB); the cap only stops a gzip/zip bomb from
# eating the runner's memory.
MAX_DECOMPRESSED = 512 * 1024 * 1024
MAX_DOWNLOAD = 128 * 1024 * 1024  # the same for the file as sent (normally gzipped, so much smaller)
_CHUNK = 1024 * 1024


class NotXML(ValueError):
    pass


class TooLarge(NotXML):
    """Downloaded or decompressed content over its cap. A NotXML, so the downloader does not fetch it again."""


def _read_capped(f, limit: int) -> bytes:
    out = bytearray()
    while True:
        chunk = f.read(_CHUNK)
        if not chunk:
            return bytes(out)
        out += chunk
        if len(out) > limit:
            raise TooLarge(f"decompressed size over {limit} bytes")


def decompress(data: bytes, limit: int | None = None) -> bytes:
    limit = MAX_DECOMPRESSED if limit is None else limit
    if data[:2] == b"\x1f\x8b":
        with gzip.GzipFile(fileobj=io.BytesIO(data)) as g:
            return _read_capped(g, limit)
    if data[:2] == b"PK":
        with zipfile.ZipFile(io.BytesIO(data)) as z, z.open(z.namelist()[0]) as f:
            return _read_capped(f, limit)
    return data


def looks_like_xml(data: bytes) -> bool:
    """True when decompressed file content starts like an XML document (UTF-8 with or without BOM, or UTF-16)."""
    if data[:2] in (b"\xff\xfe", b"\xfe\xff"):
        return True
    return data.lstrip(b"\xef\xbb\xbf \t\r\n")[:1] == b"<"


class Downloader:
    """One FTPS connection per thread, reconnecting on failure."""

    def __init__(self) -> None:
        self._local = threading.local()

    def _ftp(self) -> FTP_TLS:
        ftp = getattr(self._local, "ftp", None)
        if ftp is None:
            ftp = connect()
            self._local.ftp = ftp
        return ftp

    def _drop(self) -> None:
        ftp = getattr(self._local, "ftp", None)
        self._local.ftp = None
        if ftp is not None:
            try:
                ftp.close()
            except Exception:  # noqa: BLE001
                pass

    def get(self, name: str, tries: int = 5) -> bytes:
        last: Exception | None = None
        for attempt in range(tries):
            if isinstance(last, NotXML):
                break  # the file itself is bad; downloading it again won't help
            try:
                buf = bytearray()

                def write(chunk: bytes) -> None:
                    if len(buf) + len(chunk) > MAX_DOWNLOAD:
                        raise TooLarge(f"download over {MAX_DOWNLOAD} bytes")
                    buf.extend(chunk)

                self._ftp().retrbinary("RETR " + name, write)
                raw = bytes(buf)
                data = decompress(raw)
                if not looks_like_xml(data):
                    # e.g. the "RNSMWARE..." content of the .locked files seen on 2026-12-19
                    raise NotXML(f"not XML ({len(raw)} bytes, starts {raw[:24]!r})")
                return data
            except TooLarge as e:
                last = e
                self._drop()  # the transfer may have been cut in the middle; the connection can't be used again
            except NotXML as e:
                last = e
            except Exception as e:  # noqa: BLE001
                last = e
                self._drop()
                time.sleep(2 * (attempt + 1))
        raise RuntimeError(f"download failed for {name}: {last!r}")


def deltas_after(files: list[RemoteFile], kind: str, store: str, after_ts: str) -> list[RemoteFile]:
    """Intraday partial files (kind 'price' / 'promo') for a store, newer than the full file, oldest first."""
    return sorted((f for f in files if f.kind == kind and f.store == store and f.ts > after_ts), key=lambda f: f.ts)
