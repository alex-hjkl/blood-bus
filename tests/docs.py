"""Prepare the published Blood examples for the package consumer test."""
from pathlib import Path
import re
import sys


def snippets(path):
    return re.findall(r"^```blood\n(.*?)^```$", path.read_text(), re.M | re.S)


app = Path(sys.argv[1])
demo, = snippets(Path("README.md"))
(app / "demo.blood").write_text(demo)
count = 0
for guide in sorted(Path("docs").glob("*.md")):
    for index, code in enumerate(snippets(guide)):
        # Check each fragment in isolation with only the documented inputs.
        name = f"{guide.stem}_{index}"
        (app / f"{name}.blood").write_text(
            f"namespace app.guides\n"
            f"pub fn {name}(mut c: bus.Connection, until: u64)\n"
            f"    needs {{ std.os.Libc, std.sys.Clock, std.sys.Env, std.sys.Fs, std.sys.Net, std.sys.Poll, std.sys.Random }}\n"
            f"    fails {{ bus.Error, std.sys.IoError }} {{\n"
            f"{code}}}\n"
        )
        count += 1
print(f"Prepared the README client and {count} guide examples")
