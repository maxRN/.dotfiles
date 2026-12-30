"""Merge Nix preferences into Jellyfin's writable files before it starts."""
import json
from pathlib import Path
import sys
import tempfile
import xml.etree.ElementTree as ET


def write(path, data):
    if path.exists() and path.read_bytes() == data:
        return
    path.parent.mkdir(parents=True, exist_ok=True)
    with tempfile.NamedTemporaryFile(dir=path.parent, delete=False) as tmp:
        tmp.write(data)
    Path(tmp.name).replace(path)


def merge(node, settings):
    # Jellyfin serializes lists as repeated elements. Only lists named in
    # the configuration are authoritative. Leave other fields alone.
    for key, value in settings.items():
        old = node.findall(key)
        values = value if isinstance(value, list) else [value]
        for extra in old[len(values):]:
            node.remove(extra)
        for index, item in enumerate(values):
            child = old[index] if index < len(old) else ET.SubElement(node, key)
            if isinstance(item, dict):
                merge(child, item)
            else:
                child.text = str(item).lower() if isinstance(item, bool) else str(item)


def update(path, tag, settings):
    root = ET.parse(path).getroot() if path.exists() else ET.Element(tag)
    if root.tag != tag:
        raise ValueError(f"Unexpected document type in {path}")
    before = ET.tostring(root)
    merge(root, settings)
    if before != ET.tostring(root):
        ET.indent(root)
        write(path, ET.tostring(root, encoding="utf-8", xml_declaration=True))


def apply(state, settings):
    roots = {"system": "ServerConfiguration", "network": "NetworkConfiguration",
             "encoding": "EncodingOptions"}
    for key, fields in settings["server"].items():
        update(state / "config" / f"{key}.xml", roots[key], fields)
    for name, fields in settings["plugins"].items():
        file = state / "plugins/configurations" / f"Jellyfin.Plugin.{name}.xml"
        update(file, "PluginConfiguration", fields)
    for name, library in settings["libraries"].items():
        directory = state / "root/default" / name
        update(directory / "options.xml", "LibraryOptions", library["options"])
        write(directory / (library["collection"] + ".collection"), b"")
        write(directory / (library["folder"] + ".mblink"), library["path"].encode())


if __name__ == "__main__":
    apply(Path(sys.argv[1]), json.loads(Path(sys.argv[2]).read_text()))
