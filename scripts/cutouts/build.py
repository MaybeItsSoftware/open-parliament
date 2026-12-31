#!/usr/bin/env python3
"""Build assets/cutouts/: greyscale portrait cutouts plus scissor-cut outlines.

Safe to interrupt and re-run: finished members are skipped. See README.md.
"""

import argparse
import io
import json
import random
import re
import sys
import time
import urllib.error
import urllib.request
from pathlib import Path

import cv2
import numpy as np
from PIL import Image, ImageOps
from rembg import new_session, remove
from scipy import ndimage
from skimage import measure

HERE = Path(__file__).resolve().parent
API = "https://members-api.parliament.uk/api/Members"
USER_AGENT = "OpenParliamentCutouts/1.0 (https://github.com/MaybeItsSoftware/open-parliament)"
SPEAKER_ID = 467
PM_ID = 1427

WORK_WIDTH = 600  # the outline parameters were approved at this width
OUT_WIDTH = 420
# Half and full length portraits are cropped to the framing of a typical one:
# face width as a share of the picture, and headroom in face widths.
SMALL_FACE = 0.29
FACE_WIDTH = 0.35
HEADROOM = 0.64
MODEL = "u2net_human_seg"
# Portraits the usual model gets wrong (5286: loses a shoulder).
MODEL_OVERRIDES = {5286: "isnet-general-use"}
PAD = 70

CC_BY_3 = "Attribution 3.0 Unported (CC BY 3.0)"
STATEMENT_URL = "https://members.parliament.uk/member/1427/portrait"
PORTRAIT_CREDIT = (
    "Member portraits © UK Parliament. "
    '"All these photos are released under an Attribution 3.0 Unported (CC BY 3.0) '
    "licence. This means that you can use, share and adapt it, as long as you give "
    "proper attribution, provide a link to the licence, and indicate if changes were "
    'made to the image." '
    f"({STATEMENT_URL}, as archived 5 December 2026). "
    "Licence: https://creativecommons.org/licenses/by/3.0/. "
    "Changes: cropped, resized, converted to greyscale, background removed."
)
LICENCES = {
    "OGL 3": "Open Government Licence v3.0, https://www.nationalarchives.gov.uk/doc/open-government-licence/version/3/",
    "CC BY 3.0": "CC BY 3.0, https://creativecommons.org/licenses/by/3.0/",
    "CC BY 4.0": "CC BY 4.0, https://creativecommons.org/licenses/by/4.0/",
    "Public domain": "Public domain",
}


def fetch(url, delay, tries=5):
    """GET with retries. Returns None on 404."""
    for attempt in range(tries):
        time.sleep(delay)
        try:
            request = urllib.request.Request(url, headers={"User-Agent": USER_AGENT})
            with urllib.request.urlopen(request, timeout=60) as response:
                return response.read()
        except urllib.error.HTTPError as error:
            if error.code == 404:
                return None
            failure = error
        except (urllib.error.URLError, TimeoutError, ConnectionError) as error:
            failure = error
        if attempt == tries - 1:
            raise failure
        time.sleep(2 ** (attempt + 1))


def portrait(member_id, delay):
    """The 3:4 official portrait, or None if the member has none.

    The server's cache sometimes returns a copy stripped of its metadata, which
    holds the photographer and licence, so ask again past the cache.
    """
    url = f"{API}/{member_id}/Portrait?cropType=ThreeFour&webVersion=false"
    data = fetch(url, delay)
    if data is not None and b"<x:xmpmeta" not in data:
        data = fetch(f"{url}&uncached={time.time_ns()}", delay)
    return data


def current_commons_members(delay):
    members, skip = {}, 0
    while True:
        url = f"{API}/Search?House=1&IsCurrentMember=true&skip={skip}&take=20"
        page = json.loads(fetch(url, delay))
        for item in page["items"]:
            members[item["value"]["id"]] = item["value"]["nameDisplayAs"]
        skip += len(page["items"])
        if not page["items"] or skip >= page["totalResults"]:
            break
    members.setdefault(SPEAKER_ID, "Speaker")
    return dict(sorted(members.items()))


def metadata_field(data, tag):
    """Read one Dublin Core field from the XMP packet of a JPEG."""
    text = data.decode("utf-8", "replace")
    match = re.search(rf"<{tag}[ >](.*?)</{tag}>", text, re.S)
    if not match:
        return None
    value = " ".join(re.sub(r"<[^>]+>", " ", match.group(1)).split())
    return value or None


def photographer(data):
    """Who to credit: dc:creator, else the Photoshop credit line."""
    creator = metadata_field(data, "dc:creator")
    if creator:
        return creator
    match = re.search(rb'photoshop:Credit(?:="|>)([^"<]+)', data)
    return match.group(1).decode("utf-8", "replace").strip() if match else None


def frame(image):
    """Crop a distant portrait to head and shoulders; leave others alone."""
    small = image.resize(
        (WORK_WIDTH, round(image.height * WORK_WIDTH / image.width)), Image.LANCZOS
    )
    detector = cv2.FaceDetectorYN.create(str(HERE / "yunet.onnx"), "", small.size, 0.7)
    faces = detector.detect(np.array(small)[:, :, ::-1].copy())[1]
    if faces is None:
        return image
    x, y, w, _ = max(faces, key=lambda f: f[2] * f[3])[:4]
    if w / small.width >= SMALL_FACE:
        return image
    scale = image.width / small.width
    x, y, w = x * scale, y * scale, w * scale
    width = w / FACE_WIDTH
    height = width * 4 / 3
    left = min(max(0, x + w / 2 - width / 2), image.width - width)
    top = max(0, y - HEADROOM * w)
    return image.crop(
        (round(left), round(top), round(left + width), round(min(image.height, top + height)))
    )


def silhouette(image, session):
    """Alpha of the largest person in the picture, and its hard mask."""
    alpha = np.array(remove(image, session=session))[:, :, 3]
    mask = alpha > 128
    labels, count = ndimage.label(mask)
    if not count:
        return None, None
    sizes = ndimage.sum(mask, labels, range(1, count + 1))
    mask = labels == 1 + np.argmax(sizes)
    # Keep the soft edge next to the silhouette, drop detached blobs.
    near = ndimage.binary_dilation(mask, iterations=4)
    return (alpha * near).astype("uint8"), mask


def scissor_outline(mask, seed):
    """Rough scissor cut: thick border, straight uneven snips, the odd notch."""
    height, width = mask.shape
    canvas = np.zeros((height + PAD, width + 2 * PAD), bool)
    canvas[PAD:, PAD:-PAD] = mask
    fat = ndimage.distance_transform_edt(~canvas) <= 25
    fat = np.pad(fat, ((0, 2), (0, 0)))
    contour = max(measure.find_contours(fat.astype(float), 0.5), key=len)
    rng = random.Random(seed)
    poly = measure.approximate_polygon(contour, tolerance=8)
    cy, cx = contour.mean(axis=0)
    points = []

    def push(y, x, jitter):
        distance = ((x - cx) ** 2 + (y - cy) ** 2) ** 0.5 or 1
        points.append((x + (x - cx) / distance * jitter, y + (y - cy) / distance * jitter))

    for (y, x), (y2, x2) in zip(poly[:-1], poly[1:]):
        push(y, x, rng.uniform(-3, 7))
        length = ((y2 - y) ** 2 + (x2 - x) ** 2) ** 0.5
        steps = int(length // 80) + 1
        for k in range(1, steps):
            f = k / steps
            push(y + (y2 - y) * f, x + (x2 - x) * f, rng.uniform(-3, 4))
    return [(x - PAD, y - PAD) for x, y in points]


def cut(image, seed, session, destination):
    """Write the cutout and return (index entry, warnings)."""
    image = image.resize(
        (WORK_WIDTH, round(image.height * WORK_WIDTH / image.width)), Image.LANCZOS
    )
    alpha, mask = silhouette(image, session)
    if mask is None:
        return None, ["no person found"]

    warnings = []
    cover = mask.mean()
    if not 0.2 <= cover <= 0.85:
        warnings.append(f"silhouette covers {cover:.0%}")
    if mask[-3:].any(axis=0).mean() < 0.35:
        warnings.append("narrow or missing base")
    if mask[0].any():
        warnings.append("touches top")
    soft = ((alpha > 25) & (alpha < 230)).sum() / max(mask.sum(), 1)
    if soft > 0.06:
        warnings.append(f"soft edge {soft:.0%}")

    scale = OUT_WIDTH / WORK_WIDTH
    size = (OUT_WIDTH, round(image.height * scale))
    outline = [[round(x * scale), round(y * scale)] for x, y in scissor_outline(mask, seed)]
    grey = ImageOps.autocontrast(ImageOps.grayscale(image), cutoff=1).resize(size, Image.LANCZOS)
    alpha = Image.fromarray(alpha).resize(size, Image.LANCZOS)
    a = np.array(alpha)
    g = np.where(a == 0, 0, np.array(grey)).astype("uint8")
    out = Image.merge("RGBA", [Image.fromarray(g)] * 3 + [alpha])
    temporary = destination.with_suffix(".tmp")
    out.save(temporary, "WEBP", quality=78, alpha_quality=90, method=6)
    temporary.replace(destination)
    return {"w": size[0], "h": size[1], "outline": outline}, warnings


def write_json(path, data):
    temporary = path.with_suffix(".tmp")
    temporary.write_text(json.dumps(data, ensure_ascii=False, separators=(",", ":")) + "\n")
    temporary.replace(path)


def read_json(path, default):
    return json.loads(path.read_text()) if path.exists() else default


def pm_variants(args, session, out):
    photos = json.loads((HERE / "pm_photos.json").read_text())
    variants = []
    (out / "variants").mkdir(exist_ok=True)
    for photo in photos:
        if "SA" in photo["licence"]:
            print(f"PM photo {photo['key']}: dropped, share-alike ({photo['licence']})")
            continue
        name = f"{photo['key']:02d}.jpg"
        cached = args.cache / "pm" / name
        local = args.pm_dir / name if args.pm_dir else None
        if local and local.exists():
            data = local.read_bytes()
        elif cached.exists():
            data = cached.read_bytes()
        else:
            data = fetch(photo["url"], max(args.delay, 2))
            if data is None:
                sys.exit(f"PM photo {photo['key']}: not found at {photo['url']}")
            cached.parent.mkdir(parents=True, exist_ok=True)
            cached.write_bytes(data)
        image = Image.open(io.BytesIO(data)).convert("RGB")
        if list(image.size) != photo["size"]:
            sys.exit(
                f"PM photo {photo['key']}: got {image.size}, face box is for {photo['size']}. "
                "The source changed; check it and update pm_photos.json."
            )
        # Head and shoulders around the face.
        x, y, w, h = photo["face"]
        image = image.crop(
            (
                int(max(0, x - 1.3 * w)),
                int(max(0, y - 0.7 * h)),
                int(min(image.width, x + 2.3 * w)),
                int(min(image.height, y + 3 * h)),
            )
        )
        file = f"variants/{PM_ID}_{len(variants)}.webp"
        entry, warnings = cut(image, photo["key"], session, out / file)
        if entry is None:
            sys.exit(f"PM photo {photo['key']}: no person found")
        if warnings:
            print(f"PM photo {photo['key']} ({file}): {', '.join(warnings)}")
        variants.append(
            {
                "file": file,
                **entry,
                "credit": f"{photo['by']}, “{photo['title']}”, via Wikimedia Commons. "
                "Cropped, converted to greyscale, background removed.",
                "licence": LICENCES[photo["licence"]],
                "source": photo["page"],
            }
        )
    return variants


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--out", type=Path, default=HERE.parents[1] / "assets" / "cutouts")
    parser.add_argument("--cache", type=Path, default=Path.home() / ".cache" / "op-cutouts")
    parser.add_argument("--pm-dir", type=Path, help="folder of already downloaded PM photos (NN.jpg)")
    parser.add_argument("--delay", type=float, default=0.3, help="seconds before each request")
    parser.add_argument("--only", type=int, nargs="*", help="rebuild just these member ids")
    parser.add_argument("--force", action="store_true", help="rebuild everything")
    args = parser.parse_args()

    out = args.out
    out.mkdir(parents=True, exist_ok=True)
    (args.cache / "src").mkdir(parents=True, exist_ok=True)
    index = read_json(out / "index.json", {"members": {}})
    report_path = args.cache / "report.json"
    report = read_json(report_path, {"missing": {}, "warnings": {}})

    members = current_commons_members(args.delay)
    print(f"{len(members)} current Commons members (including the Speaker)", flush=True)
    session = new_session(MODEL)

    def save():
        ordered = dict(sorted(index["members"].items(), key=lambda kv: int(kv[0])))
        write_json(out / "index.json", {"members": ordered, "portraitCredit": PORTRAIT_CREDIT})
        write_json(report_path, report)

    done = 0
    for member_id, name in members.items():
        key = str(member_id)
        destination = out / f"{member_id}.webp"
        if args.only is not None:
            if member_id not in args.only:
                continue
        elif not args.force and destination.exists() and key in index["members"]:
            continue

        source = args.cache / "src" / f"{member_id}.jpg"
        info_path = source.with_suffix(".json")
        if not (source.exists() and info_path.exists()):
            data = portrait(member_id, args.delay)
            if data is None:
                report["missing"][key] = name
                print(f"{member_id} {name}: no official portrait", flush=True)
                continue
            ccby = CC_BY_3.encode() in data
            creator = photographer(data)
            image = frame(Image.open(io.BytesIO(data)).convert("RGB"))
            # Cache a small copy only; the originals are over a gigabyte in total.
            image.resize(
                (WORK_WIDTH, round(image.height * WORK_WIDTH / image.width)), Image.LANCZOS
            ).save(source, quality=95)
            write_json(info_path, {"ccby": ccby, "creator": creator})
        info = json.loads(info_path.read_text())

        override = MODEL_OVERRIDES.get(member_id)
        entry, warnings = cut(
            Image.open(source).convert("RGB"),
            member_id,
            new_session(override) if override else session,
            destination,
        )
        report["missing"].pop(key, None)
        report["warnings"].pop(key, None)
        if entry is None:
            report["warnings"][key] = [name, *warnings]
            continue
        if warnings:
            report["warnings"][key] = [name, *warnings]
        creator = info["creator"]
        if creator:
            creator = creator.replace(f"({CC_BY_3})", "").replace("/ UK Parliament", "").strip()
        entry["credit"] = "© UK Parliament" + (f" / {creator}" if creator else "")
        # Only set where the photograph's own metadata says so.
        if info["ccby"]:
            entry["licence"] = LICENCES["CC BY 3.0"]
        index["members"][key] = entry
        done += 1
        if done % 20 == 0:
            save()
            print(f"{done} built, at member {member_id}", flush=True)

    if args.only is None:
        # Drop people who are no longer MPs.
        for key in [k for k in index["members"] if int(k) not in members]:
            del index["members"][key]
            (out / f"{key}.webp").unlink(missing_ok=True)

    if str(PM_ID) in index["members"]:
        index["members"][str(PM_ID)]["variants"] = pm_variants(args, session, out)
    save()

    files = list(out.rglob("*.webp"))
    total = sum(f.stat().st_size for f in files) + (out / "index.json").stat().st_size
    print(f"built this run: {done}")
    print(f"members with a cutout: {len(index['members'])}")
    print(f"no official portrait: {len(report['missing'])}")
    print(f"flagged masks: {len(report['warnings'])} (see {report_path})")
    print(f"webp files: {len(files)}, total with index.json: {total / 1e6:.1f} MB")


if __name__ == "__main__":
    main()
