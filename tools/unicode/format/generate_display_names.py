#!/usr/bin/env python3
"""Generate CLDR locale display names.

Usage:
    generate_display_names.py cldr-common-48.zip out_dir

Reads `localeDisplayNames` (languages, scripts, territories, variants, types,
and display patterns) and `dates/fields` for each locale, resolves the parent
chain, and emits a `CJLD` v2 blob with long/short names, dialect names,
calendar names, and date-time field names.
"""

from __future__ import annotations

import re
import struct
import sys
import xml.etree.ElementTree as ET
import zipfile
from pathlib import Path

LOCALES = (
    "af", "ak", "am", "ar", "az", "be", "bg", "bn", "bs", "ca", "ccp",
    "chr", "cs", "cy", "da", "de", "de-AT", "de-CH", "ee", "el", "en",
    "en-001", "en-AU", "en-CA", "en-GB", "en-IN", "eo", "es", "es-419",
    "es-MX", "et", "eu", "fa", "fa-AF", "ff", "fi", "fil", "fo", "fr",
    "fr-BE", "fr-CA", "ga", "gl", "gu", "he", "hi", "hr", "hu",
    "hy", "id", "is", "it", "ja", "ka", "kk", "km", "kn", "ko", "ky",
    "lb", "lo", "lrc", "lt", "lv", "mk", "ml", "mn", "mr", "ms",
    "mt", "my", "nb", "ne", "nl", "nl-BE", "nn", "no", "pa", "pl", "ps",
    "pt", "pt-PT", "qu", "ro", "ru", "se", "si", "sk", "sl", "sq", "sr",
    "su", "sv", "sw", "ta", "te", "th", "tr", "uk", "ur",
    "uz", "vec", "vi", "yue", "yue-Hans", "zh", "zh-Hant", "zu",
)

PARENT = {
    "de-AT": "de", "de-CH": "de", "en-001": "en", "en-AU": "en-001",
    "en-CA": "en-001", "en-GB": "en-001", "en-IN": "en-001",
    "es-419": "es", "es-MX": "es-419", "fa-AF": "fa", "fr-BE": "fr",
    "fr-CA": "fr", "nb": "no", "nn": "no", "nl-BE": "nl", "pt-PT": "pt",
    "yue-Hans": "yue", "zh-Hant": "root",
}

DEFAULT_PATTERN = "{0} ({1})"
DEFAULT_SEPARATOR = "{0}, {1}"
DEFAULT_KEY_TYPE = "{0}: {1}"

# Map indices, mirrored by display_names.zig.
LANG_LONG = 0
LANG_SHORT = 1
LANG_VARIANT = 2
SCRIPT_LONG = 3
SCRIPT_SHORT = 4
REGION_LONG = 5
REGION_SHORT = 6
VARIANT_LONG = 7
VARIANT_SHORT = 8
CALENDAR = 9
FIELD_LONG = 10
FIELD_SHORT = 11
FIELD_NARROW = 12
MAP_COUNT = 13


def parent_chain(locale: str) -> list[str]:
    chain = []
    current = locale
    seen: set[str] = set()
    while current not in seen:
        seen.add(current)
        chain.append(current)
        if current == "root":
            break
        parent = PARENT.get(current)
        if parent is None:
            parent = re.split(r"[-_]", current)[0]
        if parent == current:
            parent = "root"
        current = parent
    if chain[-1] != "root":
        chain.append("root")
    return chain


def normalize_field_type(raw: str) -> str:
    if raw == "dayperiod":
        return "dayPeriod"
    if raw == "zone":
        return "timeZoneName"
    return raw


def main() -> int:
    if len(sys.argv) != 3:
        print(__doc__.strip(), file=sys.stderr)
        return 2
    archive_path = Path(sys.argv[1])
    out_dir = Path(sys.argv[2])
    out_dir.mkdir(parents=True, exist_ok=True)

    strings = bytearray(b"\x00")
    offsets: dict[str, int] = {"": 0}

    def intern(value: str) -> int:
        if not value:
            return 0
        if value in offsets:
            return offsets[value]
        offset = len(strings)
        strings.extend(value.encode("utf-8"))
        strings.append(0)
        offsets[value] = offset
        return offset

    entry_bytes = bytearray()
    locale_bytes = bytearray()
    entry_count = 0
    with zipfile.ZipFile(archive_path) as archive:
        for locale in LOCALES:
            merged: list[dict[str, str]] = [
                {} for _ in range(MAP_COUNT)
            ]
            patterns = {
                "pattern": DEFAULT_PATTERN,
                "separator": DEFAULT_SEPARATOR,
                "keytype": DEFAULT_KEY_TYPE,
            }
            for name in parent_chain(locale):
                filename = name.replace("-", "_")
                try:
                    text = archive.read(f"common/main/{filename}.xml")
                except KeyError:
                    continue
                document = ET.fromstring(text)
                display = document.find(".//localeDisplayNames")
                if display is not None:
                    if name != "root":
                        for element in display.findall("languages/language"):
                            if element.get("draft") == "unconfirmed":
                                continue
                            alt = element.get("alt")
                            if alt is None:
                                target = LANG_LONG
                            elif alt == "short":
                                target = LANG_SHORT
                            elif alt == "variant":
                                target = LANG_VARIANT
                            else:
                                continue
                            code = element.get("type")
                            value = (element.text or "").strip()
                            if code and value:
                                merged[target].setdefault(code, value)
                        for tag, long_map, short_map in (
                            ("scripts/script", SCRIPT_LONG, SCRIPT_SHORT),
                            ("territories/territory", REGION_LONG, REGION_SHORT),
                            ("variants/variant", VARIANT_LONG, VARIANT_SHORT),
                        ):
                            for element in display.findall(tag):
                                if element.get("draft") == "unconfirmed":
                                    continue
                                alt = element.get("alt")
                                if alt is None:
                                    target = long_map
                                elif alt == "short":
                                    target = short_map
                                else:
                                    continue
                                code = element.get("type")
                                value = (element.text or "").strip()
                                if code and value:
                                    merged[target].setdefault(code, value)
                        for element in display.findall("types/type"):
                            if element.get("key") != "calendar":
                                continue
                            if element.get("draft") == "unconfirmed":
                                continue
                            if element.get("alt") is not None:
                                continue
                            if element.get("scope") == "core":
                                continue
                            code = element.get("type")
                            value = (element.text or "").strip()
                            if code and value:
                                merged[CALENDAR].setdefault(code, value)
                    element = display.find("localeDisplayPattern")
                    if element is not None:
                        for key, tag in (
                            ("pattern", "localePattern"),
                            ("separator", "localeSeparator"),
                            ("keytype", "localeKeyTypePattern"),
                        ):
                            value = element.findtext(tag)
                            if value and patterns[key] == {
                                "pattern": DEFAULT_PATTERN,
                                "separator": DEFAULT_SEPARATOR,
                                "keytype": DEFAULT_KEY_TYPE,
                            }[key]:
                                patterns[key] = value.strip()

                if name != "root":
                    for field in document.findall(".//dates/fields/field"):
                        if field.get("draft") == "unconfirmed":
                            continue
                        raw = field.get("type")
                        if not raw:
                            continue
                        display_name = field.find("displayName")
                        if display_name is None:
                            continue
                        if display_name.get("draft") == "unconfirmed":
                            continue
                        value = (display_name.text or "").strip()
                        if not value:
                            continue
                        if raw.endswith("-short"):
                            base = raw[: -len("-short")]
                            target = FIELD_SHORT
                        elif raw.endswith("-narrow"):
                            base = raw[: -len("-narrow")]
                            target = FIELD_NARROW
                        else:
                            base = raw
                            target = FIELD_LONG
                        merged[target].setdefault(
                            normalize_field_type(base), value
                        )

            flat = []
            for index in range(MAP_COUNT):
                items = sorted(merged[index].items())
                flat.append(entry_count)
                flat.append(len(items))
                for code, value in items:
                    entry_bytes += struct.pack(
                        "<II", intern(code), intern(value)
                    )
                    entry_count += 1
            id_offset = intern(locale)
            locale_bytes += struct.pack(
                "<IBB" + "IH" * MAP_COUNT + "III",
                id_offset,
                len(locale.encode("utf-8")),
                0,
                *flat,
                intern(patterns["pattern"]),
                intern(patterns["separator"]),
                intern(patterns["keytype"]),
            )
    header = bytearray(b"CJLD")
    header += struct.pack(
        "<B3xH H I I I",
        2,
        len(LOCALES),
        0,
        entry_count,
        len(strings),
        0,
    )
    blob = bytes(header + locale_bytes + entry_bytes + strings)
    (out_dir / "display_names_data.bin").write_bytes(blob)
    print(
        f"generated {len(LOCALES)} locales, {entry_count} entries, "
        f"{len(blob)} bytes",
        file=sys.stderr,
    )
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
