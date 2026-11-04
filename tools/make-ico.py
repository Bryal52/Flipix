# Packs the app icon into a Windows .ico with PNG entries: python3 tools/make-ico.py Resources/icon-1024.png out.ico
import os, struct, subprocess, sys, tempfile

src, out = sys.argv[1], sys.argv[2]
sizes = [16, 20, 24, 32, 40, 48, 64, 128, 256]
images = []
with tempfile.TemporaryDirectory() as tmp:
    for s in sizes:
        path = os.path.join(tmp, f"{s}.png")
        subprocess.run(["sips", "-z", str(s), str(s), src, "--out", path], check=True, capture_output=True)
        images.append(open(path, "rb").read())
header = struct.pack("<HHH", 0, 1, len(sizes))
offset = 6 + 16 * len(sizes)
entries = b""
for s, data in zip(sizes, images):
    entries += struct.pack("<BBBBHHII", s % 256, s % 256, 0, 0, 1, 32, len(data), offset)
    offset += len(data)
open(out, "wb").write(header + entries + b"".join(images))
print("wrote", out)
