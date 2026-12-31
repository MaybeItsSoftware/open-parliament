# Portrait cutouts

Builds `assets/cutouts/`: a greyscale, transparent-background portrait for every
current MP and the Speaker, extra photos of the Prime Minister, and
`index.json` with the scissor-cut outline for each.

```sh
python3 -m venv .venv
.venv/bin/pip install -r scripts/cutouts/requirements.txt
.venv/bin/python scripts/cutouts/build.py
.venv/bin/python scripts/cutouts/sheet.py /tmp/check.png   # look at a sample
```

- Re-running skips members already built, so an interrupted run resumes.
  `--force` rebuilds everything; `--only 467 1427` rebuilds some.
- The first run downloads the `u2net_human_seg` and `isnet-general-use` models
  (about 170 MB each). The second is only for the portraits listed in
  `MODEL_OVERRIDES`, where the first one fails.
- Half and full length portraits are cropped to head and shoulders, using the
  YuNet face detector (`yunet.onnx`, from the OpenCV Zoo, MIT licence).
- A portrait that changes at the source is only picked up after deleting its
  cached copy (or the whole cache).
- Small copies of the source portraits are cached in `~/.cache/op-cutouts`
  (`--cache`). `report.json` there lists members with no portrait and masks
  worth checking.
- Members who have stopped being MPs are removed on a full run.
- The PM photos are listed in `pm_photos.json` (the approved set, with the face
  box used for cropping). Wikimedia may refuse automated downloads; put the
  files in a folder as `00.jpg`, `01.jpg`, ... and pass `--pm-dir`.
  `<n>` in `variants/1427_<n>.webp` follows the order in that file.
- `pm_photos.json` is for member 1427. If the Prime Minister changes, replace it
  and `PM_ID` in `build.py`.
- The app does not list these folders by itself: `pubspec.yaml` needs
  `assets/cutouts/` and `assets/cutouts/variants/`.

## Licence of the official portraits: unresolved

Checked 30 December 2026. **Get confirmation before releasing.**

**For.** <https://members.parliament.uk/member/1427/portrait>, in the Internet
Archive copy of 5 December 2026
(<https://web.archive.org/web/20261205060103/https://members.parliament.uk/member/1427/portrait>):

> All these photos are released under an Attribution 3.0 Unported (CC BY 3.0)
> licence. This means that you can use, share and adapt it, as long as you give
> proper attribution, provide a link to the licence, and indicate if changes
> were made to the image.

**Against.**

- The same live page, loaded on 30 December 2026, showed the download buttons
  and a link about crediting, but not that sentence.
- The "Licence for use of Parliamentary photographic images", effective
  19 May 2025
  (<https://www.parliament.uk/contentassets/9f0f9cb9cb3d4968b3ef2be25082dd49/use-of-uk-parliament-copyright-photographs.pdf>,
  linked from the "Use of parliamentary photographic images" page), says at 2.4:

  > You may not alter or manipulate an Image in any way, for example by using AI
  > tools or similar, except for the purpose of modifying the Image so far as may
  > be technically necessary to use it in a different mode or format.

  It also bars promotional and financial-gain uses (2.6). Removing the
  background with a model is an alteration of that kind.
- The attribution page
  (<https://www.parliament.uk/site-information/copyright-parliament/use-of-parliamentary-photographic-images/official-portraits-copyright-information/>,
  archived 7 December 2026) gives credit lines (`©House of Commons` plus the
  photographer) and states no Creative Commons licence.
- Only 40 of the 635 portraits carry CC BY 3.0 in their own file metadata (as
  of 31 December 2026). Those entries have a `licence` field in `index.json`;
  the others do not.

To settle it, email photoandvideo@parliament.uk and ask whether the official MP
portraits may be cropped, made greyscale, have the background removed and be
redistributed in a free app under CC BY 3.0.

Two of the PM photos (`variants/1427_3` and `1427_6`) are House of Commons
portraits taken from Wikimedia Commons, where they are marked CC BY 3.0, so the
same question applies to them. The other nine are from other publishers under
OGL 3, CC BY 4.0 or public domain. None is share-alike.
