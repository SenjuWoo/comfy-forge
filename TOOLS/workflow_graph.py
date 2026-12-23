"""ComfyUI workflows as data: editor format to API format, and what a graph needs and offers.

ComfyUI's /prompt takes the API format ({node id: {class_type, inputs}}); its editor, its
template library and almost every shared workflow use the editor format (nodes, links,
subgraphs). The editor converts on the fly in the browser. This module does the same
conversion without a browser, for any workflow, driven by the node catalog the running
backend reports at /object_info, so a node this repository has never heard of works too.

Standard library only; no command line (TOOLS/workflow.py is the tool).
"""
import copy
import json
import os
import re
import struct
import zlib

NOTES = ("Note", "MarkdownNote")
MUTED, BYPASSED = 2, 4
# Values the editor stores after a seed-like widget; they are not node inputs.
CONTROL = ("fixed", "randomize", "increment", "decrement", "increment-wrap")
WIDGET_TYPES = ("INT", "FLOAT", "STRING", "BOOLEAN", "COMBO", "COLOR", "COMFY_DYNAMICCOMBO_V3")
# The editor draws these itself (a 3D viewport, a camera, a recorder); no node outputs them.
EDITOR_TYPES = ("LOAD_3D", "WEBCAM", "AUDIO_RECORD")
# Widgets that exist in the editor only (an upload button, an audio player).
EDITOR_WIDGETS = ("upload", "audioUI", "control_after_generate")
MODEL_EXT = (".safetensors", ".sft", ".ckpt", ".pt", ".pth", ".bin", ".gguf", ".onnx")


class ConvertError(Exception):
    """The workflow cannot be turned into an API graph without guessing."""


# ---------------------------------------------------------------------------
# Reading a workflow
# ---------------------------------------------------------------------------
def _png_text(data):
    """{keyword: text} of a PNG's text chunks; ComfyUI keeps the graph of an image there."""
    found, at = {}, 8
    while at + 12 <= len(data):
        size, kind = struct.unpack(">I4s", data[at:at + 8])
        body = data[at + 8:at + 8 + size]
        at += size + 12
        if kind == b"tEXt" and b"\0" in body:
            key, text = body.split(b"\0", 1)
            found[key.decode("latin-1")] = text.decode("utf-8", "replace")
        elif kind == b"zTXt" and b"\0" in body:
            key, text = body.split(b"\0", 1)
            found[key.decode("latin-1")] = zlib.decompress(text[1:]).decode("utf-8", "replace")
        elif kind == b"iTXt" and body.count(b"\0") >= 4:
            key, rest = body.split(b"\0", 1)
            packed, rest = rest[0], rest[2:]
            text = rest.split(b"\0", 2)[2]
            found[key.decode("latin-1")] = (zlib.decompress(text) if packed else text).decode("utf-8", "replace")
        elif kind == b"IEND":
            break
    return found


def load_workflow(path):
    """The workflow in a .json file, or the one ComfyUI embedded in a .png it saved."""
    with open(path, "rb") as fh:
        data = fh.read()
    if data[:8] == b"\x89PNG\r\n\x1a\n":
        text = _png_text(data)
        source = text.get("prompt") or text.get("workflow")
        if not source:
            raise ConvertError(f"{path} is a PNG without an embedded ComfyUI workflow")
        # A bare NaN is what older ComfyUI versions wrote for an uncached node.
        doc = json.loads(re.sub(r"\bNaN\b", "null", source))
    else:
        try:
            doc = json.loads(data.decode("utf-8-sig"))
        except (UnicodeDecodeError, ValueError) as e:
            raise ConvertError(f"{path} is not a workflow: {e}")
    return unwrap(doc, path)


def unwrap(doc, what="the file"):
    """The workflow itself, out of the wrappers it is commonly saved in."""
    if isinstance(doc, dict):
        for key in ("prompt", "workflow"):
            if "nodes" not in doc and isinstance(doc.get(key), dict):
                doc = doc[key]
    if not is_api(doc) and not (isinstance(doc, dict) and isinstance(doc.get("nodes"), list)):
        raise ConvertError(f"{what} is neither an editor workflow (nodes, links) nor an API prompt (class_type, inputs)")
    return doc


def is_api(doc):
    return isinstance(doc, dict) and bool(doc) and all(
        isinstance(n, dict) and isinstance(n.get("class_type"), str) for k, n in doc.items() if k != "extra_data")


# ---------------------------------------------------------------------------
# The node catalog (/object_info)
# ---------------------------------------------------------------------------
def input_specs(node_info):
    """[(name, spec, required)] in the order the editor lists them."""
    out = []
    for section in ("required", "optional"):
        for name, spec in ((node_info or {}).get("input", {}).get(section) or {}).items():
            out.append((name, spec if isinstance(spec, list) and spec else [spec], section == "required"))
    return out


def _options(spec):
    return spec[1] if len(spec) > 1 and isinstance(spec[1], dict) else {}


def is_widget(spec):
    kind, options = spec[0], _options(spec)
    if options.get("forceInput"):
        return False
    if isinstance(kind, str) and kind in EDITOR_TYPES:
        return True
    # A canvas or palette editor has a type of its own; a default or "no socket" gives it away.
    return isinstance(kind, list) or kind in WIDGET_TYPES or bool(
        options.get("widgetType") or options.get("socketless") or "default" in options)


def choices(spec):
    """The values a dropdown accepts, or None for an input that is not a dropdown."""
    if isinstance(spec[0], list):
        return spec[0]
    options = _options(spec).get("options")
    if spec[0] == "COMBO" and isinstance(options, list):
        return options
    if spec[0] == "COMFY_DYNAMICCOMBO_V3" and isinstance(options, list):
        return [o.get("key") for o in options]
    return None


def default_of(spec):
    options = _options(spec)
    if "default" in options:
        return options["default"]
    picks = choices(spec)
    if picks is not None:
        return picks[0] if picks else None
    return {"INT": 0, "FLOAT": 0.0, "STRING": "", "BOOLEAN": False, "IMAGECOMPARE": ["", ""]}.get(spec[0])


def branch_inputs(spec, value):
    """The extra inputs a dynamic dropdown shows for the chosen value."""
    for option in _options(spec).get("options") or []:
        if isinstance(option, dict) and option.get("key") == value:
            return input_specs({"input": option.get("inputs") or {}})
    return []


def find_spec(node_info, name):
    """The spec of an input, `format.quality`-style names of dynamic inputs included; None when unknown."""
    specs, prefix = input_specs(node_info), ""
    while True:
        hit = next(((n, s) for n, s, _r in specs if prefix + n == name), None)
        if hit:
            return hit[1]
        parent = next(((n, s) for n, s, _r in specs if name.startswith(prefix + n + ".")), None)
        if parent is None:
            return None
        options = _options(parent[1]).get("options") or []
        specs = [row for o in options if isinstance(o, dict) for row in input_specs({"input": o.get("inputs") or {}})]
        if not specs:
            return None
        prefix += parent[0] + "."


# ---------------------------------------------------------------------------
# Widget values of one editor node
# ---------------------------------------------------------------------------
def widget_values(node, info=None):
    """{input name: value} of one editor node.

    The values are a list in the order the editor shows them, which the node catalog
    gives. A node the catalog does not have falls back to the names newer files store
    beside the values, then to the node's own input list.
    """
    cls, values = node.get("type"), node.get("widgets_values")
    named = node.get("widgets_values_named")
    known = (info or {}).get(cls)
    if isinstance(values, dict):
        named, values = dict(values, **(named or {})), []
    values = list(values or [])
    if cls == "CustomCombo":  # its option rows are built by the editor, not listed in the catalog
        return dict(zip(["choice", "index"] + [f"option{i}" for i in range(1, len(values))], values))
    if known:
        return _catalog_values(known, values, named if isinstance(named, dict) and not values else None,
                               {e["name"] for e in node.get("inputs") or [] if e.get("widget")})
    if isinstance(named, dict):
        return {k: v for k, v in named.items() if k not in EDITOR_WIDGETS}
    names = [e["name"] for e in node.get("inputs") or [] if e.get("widget")]
    out, vi = {}, 0
    for i, name in enumerate(names):
        if vi >= len(values):
            break  # trailing widgets the editor saved no value for keep the node's default
        out[name] = values[vi]
        vi += 1
        if len(values) - vi > len(names) - i - 1 and isinstance(values[vi], str) and values[vi] in CONTROL:
            vi += 1
    if vi != len(values) and known is None and info is not None:
        return {}  # an unknown node whose values cannot be placed; it is reported as not installed
    return {k: v for k, v in out.items() if k not in EDITOR_WIDGETS}


def _fits(spec, value):
    """Whether a saved value can belong to this input."""
    if value is None:
        return True
    offered = choices(spec)
    if offered is not None:
        return value in offered
    kinds = {"INT": (int, float), "FLOAT": (int, float), "STRING": str, "BOOLEAN": bool}.get(spec[0] if isinstance(spec[0], str) else None)
    return kinds is None or (isinstance(value, kinds) and (kinds is bool or not isinstance(value, bool)))


def _catalog_values(known, values, named, shown=()):
    """The values in catalog order. Some node packs move their text boxes to the end in the editor and
    do not say so in the catalog; when the values contradict the catalog, that order is tried too."""
    specs = input_specs(known)
    out, wrong = _place(specs, values, named, shown)
    if wrong and named is None:
        moved = sorted(specs, key=lambda row: row[1][0] == "STRING" and bool(_options(row[1]).get("multiline")))
        other, still = _place(moved, values, named, shown)
        if not still:
            return other
    return out


def _place(specs, values, named, shown):
    out, at, wrong = {}, 0, 0

    def walk(specs, prefix):
        nonlocal at, wrong
        for name, spec, _required in specs:
            full = prefix + name
            if not is_widget(spec) and full not in shown:
                continue
            if named is not None:
                value = named.get(full, default_of(spec))
            elif at < len(values):
                value = values[at]
                at += 1
                wrong += not _fits(spec, value)
                if at < len(values) and isinstance(values[at], str) and values[at] in CONTROL and (
                        _options(spec).get("control_after_generate") or name in ("seed", "noise_seed")):
                    at += 1
            else:
                value = default_of(spec)
            if value is None:
                value = default_of(spec)
            if value is None and spec[0] in EDITOR_TYPES:
                value = ""  # what the editor sends for a viewport nobody touched
            if value is not None:
                out[full] = value
            if spec[0] == "COMFY_DYNAMICCOMBO_V3":
                walk(branch_inputs(spec, value), full + ".")

    walk(specs, "")
    return out, wrong


# ---------------------------------------------------------------------------
# Editor workflow -> API graph
# ---------------------------------------------------------------------------
class _Scope:
    """One level of the workflow: the top graph, or the inside of one subgraph instance."""

    def __init__(self, doc, subs, prefix="", parent=None, instance=None):
        self.prefix, self.parent, self.instance = prefix, parent, instance
        self.nodes = {n["id"]: n for n in doc.get("nodes") or []}
        self.links = {}
        for link in doc.get("links") or []:
            if isinstance(link, dict):
                self.links[link["id"]] = (link["origin_id"], link["origin_slot"], link["target_id"], link["target_slot"])
            elif link:
                self.links[link[0]] = tuple(link[1:5])
        self.doc, self.subs, self.children = doc, subs, {}
        for nid, node in self.nodes.items():
            if node.get("type") in subs:
                self.children[nid] = _Scope(subs[node["type"]], subs, f"{prefix}{nid}:", self, node)

    def instance_value(self, slot):
        """What the subgraph's own box says about its input `slot`: (True, value) or (False, None)."""
        name = self.doc["inputs"][slot]["name"]
        values = self.instance.get("widgets_values")
        named = values if isinstance(values, dict) else self.instance.get("widgets_values_named")
        if isinstance(values, dict) or (isinstance(named, dict) and named):
            return (name in named, named.get(name))
        if not values:
            return (False, None)
        order = [s["name"] for i, s in enumerate(self.doc["inputs"]) if self.feeds_widget(i)]
        if len(order) != len(values):
            order = [e["name"] for e in self.instance.get("inputs") or [] if e.get("widget")]
        if name in order and order.index(name) < len(values) and len(order) == len(values):
            return (True, values[order.index(name)])
        return (False, None)

    def fields(self, slot):
        """[(node, input entry, nested scope or None)] of what a subgraph input feeds inside."""
        inner, out = self.doc["inputNode"]["id"], []
        for origin, from_slot, target, into in self.links.values():
            entries = (self.nodes.get(target) or {}).get("inputs") or []
            if origin == inner and from_slot == slot and into < len(entries):
                out.append((self.nodes[target], entries[into], self.children.get(target)))
        return out

    def slot_of(self, entry):
        """The subgraph input an entry on this box's outside belongs to."""
        return next((i for i, spec in enumerate(self.doc["inputs"]) if spec["name"] == entry["name"]), None)

    def feeds_widget(self, slot):
        return any(entry.get("widget") or (nested and nested.slot_of(entry) is not None and nested.feeds_widget(nested.slot_of(entry)))
                   for _node, entry, nested in self.fields(slot))

    def widget_spec(self, slot, info):
        """The catalog spec of the field a subgraph input feeds; ["*"] when it is not known."""
        for node, entry, nested in self.fields(slot):
            if nested:
                spec = nested.widget_spec(nested.slot_of(entry), info) if nested.slot_of(entry) is not None else None
            else:
                spec = find_spec((info or {}).get(node.get("type")), entry["name"]) if entry.get("widget") else None
            if spec and spec != ["*"]:
                return spec
        return ["*"]


def all_subgraphs(doc, found=None):
    found = {} if found is None else found
    for sub in (doc.get("definitions") or {}).get("subgraphs") or []:
        if sub["id"] not in found:
            found[sub["id"]] = sub
            all_subgraphs(sub, found)
    return found


def _bypass_slot(node, slot):
    """The input a bypassed node hands through to output `slot`, or None."""
    inputs, outputs = node.get("inputs") or [], node.get("outputs") or []
    kind = outputs[slot].get("type") if slot < len(outputs) else None
    order = ([slot] if slot < len(inputs) else []) + list(range(len(inputs)))
    kinds = set(str(kind).split(","))
    for want in (lambda t: t == kind, lambda t: kinds & set(str(t).split(",")), lambda t: t == "*" or kind == "*"):
        hit = next((i for i in order if want(inputs[i].get("type"))), None)
        if hit is not None:
            return hit
    return None


class _Converter:
    def __init__(self, info, values=None):
        self.info, self.values = info, values or {}

    def input_source(self, scope, node, entry):
        """What feeds one input: ("link", [id, slot]), ("value", v), ("kept", v) or None.

        "kept" is the value of the field inside a box whose outside says nothing: the field
        keeps it, and another input on the same line gets it too."""
        lid = entry.get("link")
        if lid is None:
            return None
        if lid not in scope.links:
            raise ConvertError(f"node {scope.prefix}{node['id']} ({node.get('type')}) names link {lid}, which does not exist")
        return self.output(scope, scope.links[lid][0], scope.links[lid][1])

    def output(self, scope, nid, slot, depth=0):
        if depth > 500:
            raise ConvertError("the workflow's links run in a circle")
        if scope.parent is not None and nid == scope.doc["inputNode"]["id"]:
            return self.outer_input(scope, slot)
        node = scope.nodes.get(nid)
        if node is None or node.get("mode") == MUTED:
            return None
        cls, entries = node.get("type"), node.get("inputs") or []
        if node.get("mode") == BYPASSED:
            through = _bypass_slot(node, slot)
            return None if through is None else self.input_source(scope, node, entries[through])
        if cls == "Reroute":
            return self.input_source(scope, node, entries[0]) if entries else None
        if cls == "PrimitiveNode":
            values = node.get("widgets_values") or []
            return ("value", values[0]) if values else None
        if cls == "GetNode":
            name = (node.get("widgets_values") or [None])[0]
            level = scope
            while level is not None:
                for other in level.nodes.values():
                    if other.get("type") == "SetNode" and (other.get("widgets_values") or [None])[0] == name and other.get("inputs"):
                        return self.input_source(level, other, other["inputs"][0])
                level = level.parent
            return None
        if cls == "SetNode":
            return self.input_source(scope, node, entries[0]) if entries else None
        if nid in scope.children:
            inner = scope.children[nid]
            out_id = inner.doc["outputNode"]["id"]
            for origin, out, target, into in inner.links.values():
                if target == out_id and into == slot:
                    return self.output(inner, origin, out, depth + 1)
            return None
        return ("link", [f"{scope.prefix}{nid}", slot])

    def outer_input(self, scope, slot):
        """A subgraph input seen from inside: the link into the box, else the value typed on it."""
        name = scope.doc["inputs"][slot]["name"]
        chosen = (scope.prefix[:-1], name)
        if chosen in self.values:
            return ("value", self.values[chosen])
        entry = next((e for e in scope.instance.get("inputs") or [] if e["name"] == name), None)
        if entry is not None and entry.get("link") is not None:
            return self.input_source(scope.parent, scope.instance, entry)
        return self.box_value(scope, slot)

    def box_value(self, scope, slot):
        given, value = scope.instance_value(slot)
        if given and value is not None:
            return ("value", value)
        for node, entry, nested in scope.fields(slot):
            if nested:
                inner = nested.slot_of(entry)
                found = self.box_value(nested, inner) if inner is not None else None
                if found:
                    return ("kept", found[1])
            elif entry.get("widget"):
                kept = widget_values(node, self.info).get(entry["name"])
                if kept is not None:
                    return ("kept", kept)
        return None

    def emit(self, scope, graph, switches):
        for nid, node in scope.nodes.items():
            cls = node.get("type")
            if node.get("mode") in (MUTED, BYPASSED) or cls in NOTES + ("Reroute", "PrimitiveNode", "GetNode", "SetNode"):
                continue
            if nid in scope.children:
                self.emit(scope.children[nid], graph, switches)
                continue
            inputs = widget_values(node, self.info)
            if cls == "PrimitiveBoolean" and node.get("title") in switches:
                inputs["value"] = bool(switches.pop(node["title"]))
            linked = set()
            for entry in node.get("inputs") or []:
                source = self.input_source(scope, node, entry)
                if source is not None and source[0] == "link":
                    inputs[entry["name"]] = source[1]
                    linked.add(entry["name"])
                elif source is not None and (source[0] == "value" or entry["name"] not in inputs):
                    inputs[entry["name"]] = source[1]
            for name, value in inputs.items():
                if isinstance(value, list) and name not in linked:
                    inputs[name] = {"__value__": value}  # /prompt reads a bare list as a link
            graph[f"{scope.prefix}{nid}"] = {"class_type": cls, "inputs": inputs,
                                            "_meta": {"title": node.get("title") or cls}}


def box_inputs(doc, info):
    """[{node, name, label, spec, value, box}] of the inputs an author put on the outside of subgraph boxes."""
    if is_api(doc):
        return []
    rows, convert = [], _Converter(info)
    for nid, inner in _Scope(doc, all_subgraphs(doc)).children.items():
        if inner.instance.get("mode") in (MUTED, BYPASSED):
            continue
        entries = {e["name"]: e for e in inner.instance.get("inputs") or []}
        for slot, spec in enumerate(inner.doc["inputs"]):
            entry = entries.get(spec["name"]) or {}
            if entry.get("link") is not None or not inner.feeds_widget(slot):
                continue
            source = convert.box_value(inner, slot)
            rows.append({"node": nid, "name": spec["name"], "label": entry.get("label") or spec.get("label") or spec["name"],
                         "spec": inner.widget_spec(slot, info), "value": source[1] if source else None,
                         "box": inner.instance.get("title") or inner.doc.get("name")})
    return rows


def to_api(doc, info=None, switches=None, values=None):
    """Any workflow (editor or API format) -> API graph {node id: {class_type, inputs, _meta}}.

    `info` is the backend's /object_info; without it, only workflows that store their
    value names convert. `switches` sets PrimitiveBoolean nodes by title; `values` sets
    inputs on subgraph boxes, {(box id, input name): value}.
    """
    if is_api(doc):
        return {str(k): dict(copy.deepcopy(n), inputs=copy.deepcopy(n.get("inputs") or {}))
                for k, n in doc.items() if k != "extra_data"}
    switches, graph = dict(switches or {}), {}
    _Converter(info, values).emit(_Scope(doc, all_subgraphs(doc)), graph, switches)
    if switches:
        raise ConvertError(f"the workflow has no switch named {', '.join(switches)}")
    return copy.deepcopy(graph)


# ---------------------------------------------------------------------------
# Simplifying a graph
# ---------------------------------------------------------------------------
def is_link(value):
    return isinstance(value, list) and len(value) == 2 and isinstance(value[0], str) and isinstance(value[1], int)


def constant(graph, value):
    """A literal, or the value of the primitive a link points at; None when it is computed."""
    if not is_link(value):
        return value
    node = graph.get(value[0])
    if node and node["class_type"].startswith("Primitive"):
        inner = node["inputs"].get("value")
        return None if is_link(inner) else inner
    return None


def fold_switches(graph):
    """Wire the consumers of a switch whose condition is a constant straight to the chosen branch.

    ComfyUI validates both branches of a switch. The branch not taken can name a model
    that is not installed, and the whole prompt would be rejected for a file it never loads.
    """
    done = False
    while not done:
        done = True
        for nid, node in list(graph.items()):
            if node["class_type"] != "ComfySwitchNode":
                continue
            flag = constant(graph, node["inputs"].get("switch"))
            if not isinstance(flag, bool):
                continue
            chosen = node["inputs"].get("on_true" if flag else "on_false")
            if chosen is None:
                continue  # the backend decides what an unconnected branch means
            for other in graph.values():
                for key, value in other["inputs"].items():
                    if is_link(value) and value[0] == nid:
                        other["inputs"][key] = copy.deepcopy(chosen)
            del graph[nid]
            done = False
    return graph


def prune(graph, roots):
    """Only the nodes the given ones depend on."""
    keep, stack = set(), list(roots)
    while stack:
        nid = stack.pop()
        if nid in keep:
            continue
        if nid not in graph:
            raise ConvertError(f"a link points at node {nid}, which is not in the graph")
        keep.add(nid)
        stack.extend(v[0] for v in graph[nid]["inputs"].values() if is_link(v))
    return {nid: graph[nid] for nid in graph if nid in keep}


def read_value(text, key):
    """KEY=@file is that file's text, KEY=@@text is a text that starts with @."""
    if text.startswith("@@"):
        return text[1:]
    if not text.startswith("@"):
        return text
    try:
        with open(text[1:], encoding="utf-8-sig") as fh:
            return fh.read()
    except (OSError, UnicodeDecodeError) as e:
        why = "is not a text file" if isinstance(e, UnicodeDecodeError) else "was not found"
        raise ConvertError(f"--set {key}: the file {text[1:]} {why} (write @@ for a text that starts with @)")


def patch(graph, pairs):
    """Set node inputs of an API graph from KEY=VALUE texts, without a node catalog.

    KEY is NODE.input, Class.input or an input name alone. A value takes the type of the
    one it replaces; a new or linked input is read as JSON when it parses, else as text. @file reads the text from a file."""
    for pair in pairs or []:
        key, sep, text = pair.partition("=")
        key = key.strip()
        if not sep or not key:
            raise ConvertError(f"--set takes KEY=VALUE, got {pair!r}")
        head, _, tail = key.partition(".")
        hits = [(nid, tail) for nid, node in graph.items() if tail and head in (nid, node["class_type"])]
        if len(hits) > 1:
            hits = [h for h in hits if tail in graph[h[0]]["inputs"]] or hits
        hits = hits or [(nid, key) for nid, node in graph.items() if key in node["inputs"]]
        if not hits:
            known = sorted({f"{n['class_type']}.{i}" for n in graph.values() for i, v in n["inputs"].items() if not is_link(v)})
            raise ConvertError(f"--set {key}: this graph has no such input; it has {', '.join(known)}")
        text = read_value(text, key)
        for nid, name in hits:
            value = text
            if not isinstance(graph[nid]["inputs"].get(name), str):
                try:
                    value = json.loads(text)
                except ValueError:
                    pass
            graph[nid]["inputs"][name] = value


def output_nodes(graph, info):
    return [nid for nid, n in graph.items() if (info.get(n["class_type"]) or {}).get("output_node")]


# ---------------------------------------------------------------------------
# What a workflow needs
# ---------------------------------------------------------------------------
def model_links(doc):
    """{file name: {url, directory}} the workflow's author recorded for its models."""
    found = {}

    def visit(value):
        if isinstance(value, dict):
            for item in value.get("models") or []:
                if isinstance(item, dict) and item.get("name"):
                    found.setdefault(item["name"], {k: item[k] for k in ("url", "directory") if item.get(k)})
            for inner in value.values():
                visit(inner)
        elif isinstance(value, list):
            for inner in value:
                visit(inner)
        elif isinstance(value, str) and "](http" in value:
            for name, url in re.findall(r"\[([^\]\n]+)\]\((https?://[^)\s]+)\)", value):
                if name.lower().endswith(MODEL_EXT):
                    entry = found.setdefault(name, {})
                    entry.setdefault("url", url)
                    folder = re.search(r"/resolve/[^/]+/(?:.*/)?([a-z_]+)/[^/]+$", url)
                    if folder:
                        entry.setdefault("directory", folder.group(1))

    visit(doc)
    return found


def check(graph, info):
    """(unknown node classes, [(node id, input, value, options)] of dropdown values the backend does not have)."""
    unknown = sorted({n["class_type"] for n in graph.values() if n["class_type"] not in info})
    absent = []
    for nid, node in graph.items():
        known = info.get(node["class_type"])
        if not known:
            continue
        for name, value in node["inputs"].items():
            spec = find_spec(known, name)
            picks = choices(spec) if spec else None
            if picks is None or is_link(value) or isinstance(value, (list, dict)):
                continue
            # A Linux-made workflow writes loras/x with a slash; Windows lists it with a backslash.
            if value in picks:
                continue
            twin = next((p for p in picks if isinstance(p, str) and isinstance(value, str)
                         and p.replace("\\", "/") == value.replace("\\", "/")), None)
            if twin is not None:
                node["inputs"][name] = twin
            else:
                absent.append((nid, name, value, picks))
    return unknown, absent


def unconnected(graph, info):
    """[(node id, input)] of required links nothing is connected to; the backend refuses those nodes."""
    return [(nid, name) for nid, node in graph.items() for name, spec, required in input_specs(info.get(node["class_type"]))
            if required and not is_widget(spec) and not str(spec[0]).startswith("COMFY_") and name not in node["inputs"]]
