#!/usr/bin/env python3
"""Bulk-edit Zotero fields from a JSONL file, with a dry-run diff and read-back.

Each line names an item and the fields to set:

    {"key": "ABCD1234", "fields": {"DOI": "10.1234/x", "repository": ""}}

Field names are Zotero API names (DOI, extra, archiveID, publicationTitle);
"" clears a field. Creators, tags and collections take zotero-cli's own flags.

    python3 bulk-edit.py edits.jsonl          # show what would change
    python3 bulk-edit.py edits.jsonl --apply  # write, then read back

Reads use Zotero's local API (the personal library), so Zotero must be
running, and writes must go there too: check that zotero_write_capabilities
reports local writes first, since zotero-cli does not say which backend it
uses. A write that does not read back stops the batch. Stdlib, Python 3.9+.
"""

import argparse
import json
import re
import subprocess
import sys
import urllib.request

BASE = "http://localhost:23119/api"
KEY_RE = re.compile(r"^[A-Z0-9]{8}$")
DOI_RE = re.compile(r"^10\.\d{4,9}/\S+$")
CONTROL_RE = re.compile(r"[\x00-\x08\x0b-\x1f\x7f]")
NOT_FIELDS = frozenset(
    {
        "key",
        "version",
        "itemType",
        "creators",
        "tags",
        "collections",
        "relations",
        "parentItem",
        "dateAdded",
        "dateModified",
    }
)
TYPE_FIELDS = {}


def get(path):
    """Read a local API path.

    Returns:
        The decoded JSON body.
    """
    # A fixed http://localhost URL, not user input.
    with urllib.request.urlopen(BASE + path) as r:  # noqa: S310
        return json.load(r)


def fetch(key):
    """Read an item's data; the local API omits empty fields.

    Returns:
        The item's data dict.
    """
    return get(f"/users/0/items/{key}?format=json")["data"]


def type_fields(item_type):
    """List the fields an item type has, cached per type.

    Returns:
        The set of field names.
    """
    if item_type not in TYPE_FIELDS:
        rows = get(f"/itemTypeFields?itemType={item_type}")
        TYPE_FIELDS[item_type] = {f["field"] for f in rows}
    return TYPE_FIELDS[item_type]


def unique(pairs):
    """Build a JSON object, refusing a name given twice.

    Returns:
        The object as a dict.

    Raises:
        ValueError: a name appears more than once.
    """
    names = [k for k, _ in pairs]
    if len(set(names)) < len(names):
        msg = f"a name is given twice: {names}"
        raise ValueError(msg)
    return dict(pairs)


def load(path):
    """Parse the JSONL file.

    Returns:
        (edits, errors): edits as (line, key, fields) tuples.
    """
    edits, errors = [], []
    with open(path, encoding="utf-8") as f:
        for n, line in enumerate(f, 1):
            if not line.strip():
                continue
            try:
                e = json.loads(line, object_pairs_hook=unique)
            except ValueError as exc:
                errors.append(f"line {n}: bad JSON: {exc}")
                continue
            if not isinstance(e, dict):
                errors.append(f"line {n}: not a JSON object")
                continue
            key, fields = e.get("key"), e.get("fields")
            if not isinstance(key, str) or not KEY_RE.match(key):
                errors.append(f"line {n}: bad key {key!r}")
            elif not isinstance(fields, dict) or not fields:
                errors.append(f"line {n} {key}: no fields")
            else:
                edits.append((n, key, fields))
    keys = [k for _, k, _ in edits]
    dupes = sorted({k for k in keys if keys.count(k) > 1})
    errors.extend(f"{k}: on more than one line" for k in dupes)
    return edits, errors


def check(n, key, fields, data):
    """Validate one item's edits against its type.

    Returns:
        A list of error strings, empty when the edits are valid.
    """
    errors = []
    item_type = data["itemType"]
    for name, value in fields.items():
        where = f"line {n} {key}.{name}"
        if name in NOT_FIELDS:
            errors.append(f"{where}: not a plain field; use zotero-cli's flag")
        elif name not in type_fields(item_type):
            errors.append(f"{where}: no such field on a {item_type}")
        elif not isinstance(value, str):
            kind = type(value).__name__
            errors.append(f"{where}: value must be a string, got {kind}")
        elif "\t" in value:
            errors.append(f"{where}: value contains a tab (column bleed?)")
        elif CONTROL_RE.search(value):
            errors.append(f"{where}: value contains a control character")
        elif name == "DOI" and value and not DOI_RE.match(value):
            errors.append(f"{where}: not a DOI: {value!r}")
    return errors


def show(old, new, width=60):
    """Format a change, cut to where the values first differ.

    Returns:
        "'old' -> 'new'", each at most about width characters.
    """
    i = 0
    while i < min(len(old), len(new)) and old[i] == new[i]:
        i += 1
    start = max(0, i - 20) if max(len(old), len(new)) > width else 0
    lead = "…" if start else ""

    def cut(s):
        return lead + repr(s[start : start + width])[1:-1]

    return f"'{cut(old)}' -> '{cut(new)}'"


def plan(edits):
    """Read every item, validate, and keep the fields that would change.

    Returns:
        (changes, errors): changes as (key, data, fields-to-set) tuples.
    """
    changes, errors = [], []
    for n, key, fields in edits:
        try:
            data = fetch(key)
        except Exception as exc:  # noqa: BLE001 - report per key, go on
            errors.append(f"line {n} {key}: cannot read item: {exc}")
            continue
        errors.extend(check(n, key, fields, data))
        diff = {k: v for k, v in fields.items() if data.get(k, "") != v}
        if diff:
            changes.append((key, data, diff))
    return changes, errors


def apply(changes):
    """Write each item's changes through zotero-cli and read them back.

    Stops at the first item that fails, so one fault touches one item.

    Returns:
        The number of items written and read back.
    """
    for done, (key, _, diff) in enumerate(changes):
        cmd = ["zotero-cli", "edit", "--json", key]
        for name, value in diff.items():
            cmd += ["--field", f"{name}={value}"]
        # An argument list, never a shell string.
        r = subprocess.run(cmd, capture_output=True, text=True, check=False)  # noqa: S603
        try:
            after = fetch(key)
            wrong = [k for k, v in diff.items() if after.get(k, "") != v]
            note = ""
        except Exception as exc:  # noqa: BLE001 - report, then stop
            wrong, note = list(diff), f"cannot read back: {exc}\n"
        if r.returncode or wrong:
            print(
                f"FAILED {key}: exit {r.returncode}, not set: {wrong}\n"
                f"{note}{r.stdout}{r.stderr}"
                f"Stopped; {len(changes) - done - 1} item(s) not tried.",
                file=sys.stderr,
            )
            return done
    return len(changes)


def main():
    """Run the dry run, or the write with --apply.

    Returns:
        The exit status.
    """
    p = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    p.add_argument("edits", help="JSONL file of {key, fields}")
    p.add_argument("--apply", action="store_true", help="write the changes")
    args = p.parse_args()

    edits, errors = load(args.edits)
    changes, more = plan(edits)
    errors += more
    if errors:
        print("\n".join(errors), file=sys.stderr)
        print(f"{len(errors)} error(s); nothing written.", file=sys.stderr)
        return 2

    for key, data, diff in changes:
        print(f"{key}  {data.get('title', '')[:70]}")
        for name, value in diff.items():
            print(f"    {name}: {show(data.get(name, ''), value)}")
    same = len(edits) - len(changes)
    print(f"{len(changes)} item(s) to change, {same} already match.")
    if not args.apply:
        print("Dry run; pass --apply to write.")
        return 0

    done = apply(changes)
    print(f"Applied {done}/{len(changes)}, read back.")
    return 0 if done == len(changes) else 1


if __name__ == "__main__":
    sys.exit(main())
