import cv2
import os
import sys

# ============================================================
# SETTINGS — Edit these
# ============================================================
INPUT_VIDEO = r"C:\THESIS\Thesis_system\akoa\ANMR0677.mp4"

# Save to BOTH folders automatically
SIGN_TYPES = ["FSL"]

SIGN_NAME = "ALWAYS"

# Different participant per language
PARTICIPANT_CODES = {
    #"ASL": "P03",
    "FSL": "P06"
}

BASE_OUTPUT_FOLDER = r"C:\THESIS\Thesis_system\dataset\cut_clips"
# ============================================================

# Create output folders
OUTPUT_FOLDERS = {}

for sign_type in SIGN_TYPES:

    folder = os.path.join(
        BASE_OUTPUT_FOLDER,
        sign_type,
        SIGN_NAME
    )

    os.makedirs(folder, exist_ok=True)

    OUTPUT_FOLDERS[sign_type] = folder

# ============================================================
# OPEN VIDEO
# ============================================================
cap = cv2.VideoCapture(INPUT_VIDEO)

if not cap.isOpened():
    print(f"❌ Cannot open video: {INPUT_VIDEO}")
    sys.exit()

fps = cap.get(cv2.CAP_PROP_FPS)
total_frames = int(cap.get(cv2.CAP_PROP_FRAME_COUNT))
width = int(cap.get(cv2.CAP_PROP_FRAME_WIDTH))
height = int(cap.get(cv2.CAP_PROP_FRAME_HEIGHT))
duration = total_frames / fps

print(f"\n🎬 Video: {INPUT_VIDEO}")
print(f"   FPS: {fps:.1f}")
print(f"   Duration: {duration:.1f}s")
print(f"   Frames: {total_frames}")

print(f"\n💾 Saving to:")

for stype in SIGN_TYPES:
    print(
        f"   {stype} ({PARTICIPANT_CODES[stype]}): "
        f"{OUTPUT_FOLDERS[stype]}"
    )

print(f"\n📋 CONTROLS:")
print(f"   SPACE = Play/Pause")
print(f"   S     = Set START")
print(f"   E     = Set END and SAVE")
print(f"   Z     = Undo last save")
print(f"   F     = Speed UP")
print(f"   D     = Speed DOWN")
print(f"   A     = Step backward")
print(f"   G     = Step forward")
print(f"   J     = Rewind 2 sec")
print(f"   L     = Forward 2 sec")
print(f"   T     = Jump to time")
print(f"   Q     = Quit")

print(f"\n{'='*50}\n")

# ============================================================
# PLAYER VARIABLES
# ============================================================
current_frame = 0
playing = False
speed = 1.0
start_frame = None
saved_clips = []

# ============================================================
# FIND NEXT REP NUMBER
# ============================================================
rep_counter = 0

for sign_type in SIGN_TYPES:

    folder = OUTPUT_FOLDERS[sign_type]

    prefix = (
        f"{sign_type}_"
        f"{SIGN_NAME}_"
        f"{PARTICIPANT_CODES[sign_type]}_"
    )

    existing = [
        f for f in os.listdir(folder)
        if f.startswith(prefix) and f.endswith(".mp4")
    ]

    for f in existing:

        try:
            num = int(f[len(prefix):len(prefix)+3])

            if num > rep_counter:
                rep_counter = num

        except ValueError:
            continue

if rep_counter > 0:
    print(f"📂 Continuing from rep #{rep_counter+1}")

# ============================================================
# SAVE CLIP
# ============================================================
def save_clip(s_frame, e_frame):

    global rep_counter

    rep_counter += 1

    clip_paths = []

    # Create writers
    writers = {}

    for sign_type in SIGN_TYPES:

        filename = (
            f"{sign_type}_"
            f"{SIGN_NAME}_"
            f"{PARTICIPANT_CODES[sign_type]}_"
            f"{rep_counter:03d}.mp4"
        )

        output_path = os.path.join(
            OUTPUT_FOLDERS[sign_type],
            filename
        )

        fourcc = cv2.VideoWriter_fourcc(*'mp4v')

        writer = cv2.VideoWriter(
            output_path,
            fourcc,
            fps,
            (width, height)
        )

        writers[sign_type] = writer

        clip_paths.append(output_path)

    # Read original video once
    cap2 = cv2.VideoCapture(INPUT_VIDEO)

    cap2.set(cv2.CAP_PROP_POS_FRAMES, s_frame)

    cf = s_frame

    while cf < e_frame:

        ret, frame = cap2.read()

        if not ret:
            break

        for sign_type in SIGN_TYPES:
            writers[sign_type].write(frame)

        cf += 1

    cap2.release()

    # Release all writers
    for sign_type in SIGN_TYPES:
        writers[sign_type].release()

    saved_clips.append(clip_paths)

    print(f"\n✅ Saved Rep #{rep_counter}")

    for path in clip_paths:
        print(f"   - {os.path.basename(path)}")

    print(f"   Duration: {(e_frame-s_frame)/fps:.2f}s")

# ============================================================
# UNDO LAST SAVE
# ============================================================
def undo_last():

    global rep_counter

    if not saved_clips:
        print("⚠️ Nothing to undo!")
        return

    last_group = saved_clips.pop()

    for path in last_group:

        if os.path.exists(path):

            os.remove(path)

            print(f"↩️ Deleted: {os.path.basename(path)}")

    rep_counter -= 1

# ============================================================
# MAIN LOOP
# ============================================================
while True:

    cap.set(cv2.CAP_PROP_POS_FRAMES, current_frame)

    ret, frame = cap.read()

    if not ret:

        current_frame = 0
        playing = False
        continue

    display = frame.copy()

    current_time = current_frame / fps

    # ========================================================
    # UI
    # ========================================================

    cv2.rectangle(display, (0, 0), (width, 80), (30, 30, 30), -1)

    cv2.rectangle(
        display,
        (0, height-20),
        (width, height),
        (30, 30, 30),
        -1
    )

    progress = int((current_frame / total_frames) * width)

    cv2.rectangle(
        display,
        (0, height-20),
        (progress, height),
        (0, 200, 100),
        -1
    )

    # START MARKER
    if start_frame is not None:

        start_x = int((start_frame / total_frames) * width)

        cv2.rectangle(
            display,
            (start_x-2, height-20),
            (start_x+2, height),
            (0, 255, 255),
            -1
        )

    # STATUS TEXT
    status = "PLAYING" if playing else "PAUSED"

    cv2.putText(
        display,
        status,
        (10, 22),
        cv2.FONT_HERSHEY_SIMPLEX,
        0.6,
        (0, 255, 100),
        2
    )

    cv2.putText(
        display,
        f"Speed: {speed:.1f}x",
        (180, 22),
        cv2.FONT_HERSHEY_SIMPLEX,
        0.6,
        (255, 255, 255),
        1
    )

    cv2.putText(
        display,
        f"Time: {current_time:.2f}s / {duration:.1f}s",
        (10, 50),
        cv2.FONT_HERSHEY_SIMPLEX,
        0.6,
        (255, 255, 255),
        1
    )

    cv2.putText(
        display,
        f"Frame: {current_frame}/{total_frames}",
        (300, 50),
        cv2.FONT_HERSHEY_SIMPLEX,
        0.6,
        (200, 200, 200),
        1
    )

    cv2.putText(
        display,
        f"Rep: {rep_counter}",
        (550, 22),
        cv2.FONT_HERSHEY_SIMPLEX,
        0.6,
        (0, 220, 255),
        2
    )

    # START INFO
    if start_frame is not None:

        start_time_val = start_frame / fps

        cv2.putText(
            display,
            f"START: {start_time_val:.2f}s",
            (550, 50),
            cv2.FONT_HERSHEY_SIMPLEX,
            0.6,
            (0, 255, 255),
            2
        )

    # CONTROLS
    cv2.putText(
        display,
        "S=Start  E=End+Save  Z=Undo  SPACE=Play/Pause  Q=Quit",
        (5, height-25),
        cv2.FONT_HERSHEY_SIMPLEX,
        0.4,
        (200, 200, 200),
        1
    )

    cv2.namedWindow("Video Cutter — Manual", cv2.WINDOW_NORMAL)

    cv2.resizeWindow("Video Cutter — Manual", 1920, 1080)

    cv2.imshow("Video Cutter — Manual", display)

    wait_ms = max(1, int((1000 / fps) / speed))

    key = cv2.waitKey(wait_ms if playing else 30) & 0xFF

    # ========================================================
    # CONTROLS
    # ========================================================

    # PLAY / PAUSE
    if key == ord(' '):

        playing = not playing

        print(
            f"▶️ {'PLAYING' if playing else 'PAUSED'} "
            f"at {current_time:.2f}s"
        )

    # SET START
    elif key == ord('s'):

        start_frame = current_frame

        print(
            f"🟡 START set at "
            f"{current_time:.2f}s "
            f"(frame {current_frame})"
        )

    # SAVE
    elif key == ord('e'):

        if start_frame is None:

            print("⚠️ Set START first!")

        elif current_frame <= start_frame:

            print("⚠️ END must be after START!")

        else:

            end_time = current_frame / fps

            duration_clip = (
                current_frame - start_frame
            ) / fps

            print(
                f"🟢 END set at "
                f"{end_time:.2f}s"
            )

            print(
                f"⏱ Duration: "
                f"{duration_clip:.2f}s"
            )

            save_clip(start_frame, current_frame)

            start_frame = None

    # UNDO
    elif key == ord('z'):

        undo_last()

    # SPEED UP
    elif key == ord('f'):

        speed = min(speed + 0.25, 4.0)

        print(f"⚡ Speed: {speed:.2f}x")

    # SPEED DOWN
    elif key == ord('d'):

        speed = max(speed - 0.25, 0.25)

        print(f"🐢 Speed: {speed:.2f}x")

    # STEP BACK
    elif key == ord('a'):

        playing = False

        current_frame = max(0, current_frame - 1)

    # STEP FORWARD
    elif key == ord('g'):

        playing = False

        current_frame = min(
            total_frames - 1,
            current_frame + 1
        )

    # REWIND
    elif key == ord('j'):

        current_frame = max(
            0,
            current_frame - int(2 * fps)
        )

        playing = False

        print(f"⏪ {current_frame/fps:.2f}s")

    # FORWARD
    elif key == ord('l'):

        current_frame = min(
            total_frames - 1,
            current_frame + int(2 * fps)
        )

        playing = False

        print(f"⏩ {current_frame/fps:.2f}s")

    # JUMP TO TIME
    elif key == ord('t'):

        playing = False

        user_input = input(
            "\n⏱ Jump to time "
            "(seconds or mm:ss): "
        ).strip()

        try:

            if ':' in user_input:

                mins, secs = user_input.split(':')

                target_seconds = (
                    int(mins) * 60 + float(secs)
                )

            else:

                target_seconds = float(user_input)

            target_frame = int(target_seconds * fps)

            if 0 <= target_frame < total_frames:

                current_frame = target_frame

                print(
                    f"⏩ Jumped to "
                    f"{target_seconds:.2f}s"
                )

            else:

                print("⚠️ Time out of range!")

        except ValueError:

            print("⚠️ Invalid input!")

    # QUIT
    elif key == ord('q'):

        break

    # ========================================================
    # ADVANCE FRAME
    # ========================================================
    if playing:

        step = max(1, int(speed))

        current_frame += step

        if current_frame >= total_frames:

            current_frame = 0

            playing = False

            print("⏹ Reached end of video")

# ============================================================
# CLEANUP
# ============================================================
cap.release()

cv2.destroyAllWindows()

# ============================================================
# SUMMARY
# ============================================================
print(f"\n{'='*50}")

print("✅ DONE!")

print(f"\n📝 Sign: {SIGN_NAME}")

print(f"\n👥 Participants:")

for stype in SIGN_TYPES:

    print(
        f"   {stype}: "
        f"{PARTICIPANT_CODES[stype]}"
    )

print(f"\n🎞 Total reps saved: {rep_counter}")

print(f"\n📂 Output folders:")

for stype in SIGN_TYPES:

    print(f"   - {OUTPUT_FOLDERS[stype]}")

print(f"\n{'='*50}\n")