"""Generate Blood clients from a local introspection document."""
import argparse
from pathlib import Path
import re
import tempfile
import xml.etree.ElementTree as ET

import dbus

SCALARS = {
    "y": ("u8", "Byte"), "b": ("bool", "Bool"), "n": ("i16", "I16"),
    "q": ("u16", "U16"), "i": ("i32", "I32"), "u": ("u32", "U32"),
    "x": ("i64", "I64"), "t": ("u64", "U64"), "d": ("f64", "Double"),
    "s": ("str", "Text"),
}


RESERVED = set("""
    as assert bench break catch const continue defer else enum errdefer fail fails false
    fn for from if impl in is let loop match move mut namespace needs priv provide pub
    return self service struct test trait true try type use view where while yield
    c p until call reply bus std INTERFACE _
""".split())


def argument_types(node):
    signal = node.tag == "signal"
    inputs, outputs = [], []
    for index, arg in enumerate(node.findall("arg")):
        direction = arg.get("direction", "out" if signal else "in")
        if direction not in ("in", "out") or (signal and direction == "in"):
            raise ValueError(f"argument {index} has invalid direction {direction!r}")
        sig = single_type(arg, f"argument {index}")
        if direction == "in":
            inputs.append((arg.get("name", ""), sig))
        else:
            outputs.append(sig)
    return inputs, str(dbus.Signature("".join(outputs)))


def single_type(node, label):
    sig = node.get("type", "")
    if "h" in sig:
        raise ValueError(f"unsupported {label} {sig!r}: file descriptor passing is unavailable")
    try:
        if len(list(dbus.Signature(sig))) == 1:
            return sig
    except (ValueError, dbus.DBusException):
        pass
    raise ValueError(f"unsupported {label} {sig!r}: expected one complete D-Bus type")


def function(name, params, result, body):
    params = ["mut c: bus.Connection", "p: bus.Proxy", *params, "until: u64"]
    suffix = f" -> {result}" if result else ""
    return "\n".join([
        f'pub fn {name}({", ".join(params)}){suffix}',
        '    needs { std.sys.Net, std.sys.Clock, std.sys.Poll } fails { bus.Error, std.sys.IoError } {',
        '    if p.interface != INTERFACE { fail bus.Error.Name }',
        *("    " + line for line in body),
        "}",
    ])


def method(node, name):
    if node.find("annotation[@name='org.freedesktop.DBus.Method.NoReply'][@value='true']") is not None:
        raise ValueError("NoReply requires a one-way call. Use Connection.send instead")
    args, outputs = argument_types(node)
    inputs = str(dbus.Signature("".join(sig for _, sig in args)))
    params, values = [], []
    used = RESERVED.copy()
    for i, (arg, sig) in enumerate(args):
        if not re.fullmatch(r"[a-z_][a-zA-Z0-9_]*", arg) or arg in used:
            arg = f"arg{i}"
            while arg in used:
                arg += "_"
        used.add(arg)
        ty, tag = SCALARS.get(sig, ("bus.Value", None))
        params.append(f"move {arg}: {ty}")
        values.append(f".{tag}(move {arg})" if tag else f"move {arg}")
    body = [
        f'let call = p.call_typed("{name}", "{inputs}", [{", ".join(values)}])',
        'let reply = c.request(move call, until)?',
        f'reply.expect("{name}", "{outputs}")?',
    ]
    if outputs:
        body.append('bus.Body.unpack(reply.body())?' if outputs in SCALARS else 'move reply')
    result = SCALARS.get(outputs, ("bus.Message", None))[0] if outputs else ""
    return function(f"call_{name}", params, result, body)


def accessors(node, name):
    access = node.get("access")
    if access not in ("read", "write", "readwrite"):
        raise ValueError(f"invalid access {access!r}, expected read, write or readwrite")
    sig = single_type(node, "property type")
    ty = SCALARS.get(sig, ("bus.Value", None))[0]
    if "read" in access:
        body = [f'c.get_property<{ty}>(p, "{name}", until)?'] if sig in SCALARS else [
            f'let reply = c.request(p.get("{name}"), until)?',
            f'reply.into_property("{sig}")?',
        ]
        yield function(f"get_{name}", [], ty, body)
    if "write" in access:
        body = [f'c.set_property(p, "{name}", move value, until)?'] if sig in SCALARS else [
            f'let reply = c.request(p.set_typed("{name}", "{sig}", move value), until)?',
            f'reply.expect("{name}", "")?',
        ]
        yield function(f"set_{name}", [f"move value: {ty}"], "", body)


def signal(node, name):
    _, sig = argument_types(node)
    return f"""pub fn match_{name}(p: bus.Proxy) -> bus.Match fails {{ bus.Error }} {{
    if p.interface != INTERFACE {{ fail bus.Error.Name }}
    p.signal_match("{name}", "{sig}")?
}}"""


def generate(xml, interface, namespace):
    if not re.fullmatch(r"[a-z][a-z0-9_]*(\.[a-z][a-z0-9_]*)*", namespace):
        raise ValueError("use a lowercase Blood namespace such as app.bell")
    dbus.validate_interface_name(interface)
    nodes = [n for n in xml.findall("interface") if n.get("name") == interface]
    if len(nodes) != 1:
        raise ValueError(f"expected one {interface} interface on the root node")
    blocks = [
        f"// Generated by blood-bus tools/proxy.py\nnamespace {namespace}",
        f'pub const INTERFACE: str = "{interface}"',
    ]
    seen = set()
    for node in nodes[0]:
        if node.tag not in ("method", "property", "signal"):
            continue
        name = node.get("name", "")
        try:
            dbus.validate_member_name(name)
            if (node.tag, name) in seen:
                raise ValueError("duplicate declaration")
            seen.add((node.tag, name))
            if node.tag == "method":
                blocks.append(method(node, name))
            elif node.tag == "signal":
                blocks.append(signal(node, name))
            else:
                blocks.extend(accessors(node, name))
        except (ValueError, dbus.DBusException) as error:
            raise ValueError(f"{interface} {node.tag} {name!r}: {error}") from error
    return "\n\n".join(blocks)


def write_atomic(path, text):
    with tempfile.NamedTemporaryFile(dir=path.parent, mode="w", encoding="utf-8", delete=False) as out:
        temporary = Path(out.name)
        try:
            out.write(text)
            out.close()
            temporary.replace(path)
        finally:
            temporary.unlink(missing_ok=True)


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("xml")
    parser.add_argument("interface")
    parser.add_argument("namespace")
    parser.add_argument("-o", "--output", type=Path, help="atomically replace this file instead of printing")
    options = parser.parse_args()
    try:
        code = generate(ET.parse(options.xml).getroot(), options.interface, options.namespace)
        if options.output:
            write_atomic(options.output, code + "\n")
        else:
            print(code)
    except (OSError, ET.ParseError, ValueError, dbus.DBusException) as error:
        parser.error(str(error))
