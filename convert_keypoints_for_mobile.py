"""
Converts .npy keypoint recordings to compact float32 binary files for the Flutter app.

Output:
  Mobile/assets/keypoints/{LANG}_{SIGN}_{PARTICIPANT}.f32   (one per participant per sign)
  Mobile/assets/keypoints/participants.json

Binary format (.f32):
  [int32 num_frames][int32 num_features][float32 × num_frames × num_features]
  All values little-endian.

Usage:
  python convert_keypoints_for_mobile.py
"""

import os
import re
import json
import struct
import numpy as np

DATASET_DIR = r"C:\THESIS\Thesis_system\dataset\keypoints"
OUTPUT_DIR  = r"C:\THESIS\Thesis_system\Mobile\assets\keypoints"

os.makedirs(OUTPUT_DIR, exist_ok=True)

participants_found = set()
converted = 0
skipped   = 0

for lang in ("ASL", "FSL"):
    lang_dir = os.path.join(DATASET_DIR, lang)
    if not os.path.isdir(lang_dir):
        print(f"  [skip] {lang_dir} not found")
        continue

    for sign in sorted(os.listdir(lang_dir)):
        sign_dir = os.path.join(lang_dir, sign)
        if not os.path.isdir(sign_dir):
            continue

        # Group files by participant; keep the lowest-numbered recording
        by_participant: dict[str, tuple[int, str]] = {}
        for fname in os.listdir(sign_dir):
            if not fname.lower().endswith(".npy"):
                continue
            m = re.match(r".+_(P\d+)_(\d+)\.npy$", fname, re.IGNORECASE)
            if not m:
                continue
            participant = m.group(1).upper()
            num = int(m.group(2))
            if participant not in by_participant or num < by_participant[participant][0]:
                by_participant[participant] = (num, os.path.join(sign_dir, fname))

        for participant, (_, src_path) in sorted(by_participant.items()):
            participants_found.add(participant)
            out_name = f"{lang}_{sign}_{participant}.f32"
            out_path = os.path.join(OUTPUT_DIR, out_name)

            try:
                data = np.load(src_path, allow_pickle=True).astype(np.float32)
                if data.ndim == 1:
                    data = data.reshape(1, -1)
                num_frames, num_features = data.shape
                with open(out_path, "wb") as f:
                    f.write(struct.pack("<ii", num_frames, num_features))
                    f.write(data.tobytes())
                print(f"  OK  {out_name}  ({num_frames}×{num_features})")
                converted += 1
            except Exception as e:
                print(f"  ERR {out_name}: {e}")
                skipped += 1

participants = sorted(participants_found)
meta = {"participants": participants}
with open(os.path.join(OUTPUT_DIR, "participants.json"), "w") as f:
    json.dump(meta, f, indent=2)

print(f"\nDone. {converted} files converted, {skipped} skipped.")
print(f"Participants: {participants}")
print(f"Output: {OUTPUT_DIR}")
