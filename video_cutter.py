import cv2
import os
import sys

# ============================================================
# SETTINGS — Edit these
# ============================================================
INPUT_VIDEO = r"C:\THESIS\Thesis_system\akoa\ANMR0667.mp4"   # your video filename
SIGN_TYPE = "FSL"                # sign language type: FSL or ASL
SIGN_NAME = "HELLO"              # sign name
PARTICIPANT_CODE = "P06"        # participant code
OUTPUT_FOLDER = rf"C:\THESIS\Thesis_system\dataset\cut_clips\{SIGN_TYPE}\{SIGN_NAME}"
# ============================================================

os.makedirs(OUTPUT_FOLDER, exist_ok=True)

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
print(f"   FPS: {fps:.1f} | Duration: {duration:.1f}s | Frames: {total_frames}")
print(f"\n📋 CONTROLS:")
print(f"   SPACE     = Play / Pause")
print(f"   S         = Set START of clip here")
print(f"   E         = Set END of clip here and SAVE")
print(f"   Z         = UNDO last saved clip")
print(f"   F         = Speed UP  (faster)")
print(f"   D         = Speed DOWN (slower)")
print(f"   A         = Step backward 1 frame")
print(f"   G         = Step forward 1 frame")
print(f"   J         = Rewind 2 seconds")
print(f"   L         = Forward 2 seconds")
print(f"   T         = Jump to specific time (seconds or mm:ss)")
print(f"   Q         = Quit and show summary")
print(f"\n{'='*50}\n")

current_frame = 0
playing = False 
speed = 1.0
start_frame = None
saved_clips = []

# Continue rep_counter from existing files in output folder (same sign + participant)
rep_counter = 0
prefix = f"{SIGN_TYPE}_{SIGN_NAME}_{PARTICIPANT_CODE}_"
if os.path.exists(OUTPUT_FOLDER):
    existing = [f for f in os.listdir(OUTPUT_FOLDER)
                if f.startswith(prefix) and f.endswith('.mp4')]
    for f in existing:
        try:
            num = int(f[len(prefix):len(prefix)+3])
            if num > rep_counter:
                rep_counter = num
        except ValueError:
            continue
if rep_counter > 0:
    print(f"\n📂 Found {rep_counter} existing clip(s) for {SIGN_NAME} {PARTICIPANT_CODE}, continuing from #{rep_counter+1}")

def save_clip(s_frame, e_frame):
    global rep_counter
    rep_counter += 1
    filename = f"{SIGN_TYPE}_{SIGN_NAME}_{PARTICIPANT_CODE}_{rep_counter:03d}.mp4"
    output_path = os.path.join(OUTPUT_FOLDER, filename)

    cap2 = cv2.VideoCapture(INPUT_VIDEO)
    fourcc = cv2.VideoWriter_fourcc(*'mp4v')
    out = cv2.VideoWriter(output_path, fourcc, fps, (width, height))

    cap2.set(cv2.CAP_PROP_POS_FRAMES, s_frame)
    cf = s_frame
    while cf < e_frame:
        ret, frame = cap2.read()
        if not ret:
            break
        out.write(frame)
        cf += 1

    cap2.release()
    out.release()
    saved_clips.append(output_path)
    print(f"  ✅ Saved rep {rep_counter}: {filename} ({(e_frame-s_frame)/fps:.2f}s)")
    return output_path

def undo_last():
    global rep_counter
    if saved_clips:
        last = saved_clips.pop()
        if os.path.exists(last):
            os.remove(last)
            print(f"  ↩️  Undone: {os.path.basename(last)}")
            rep_counter -= 1
        else:
            print(f"  ⚠️  File not found: {last}")
    else:
        print(f"  ⚠️  Nothing to undo!")

while True:
    cap.set(cv2.CAP_PROP_POS_FRAMES, current_frame)
    ret, frame = cap.read()
    if not ret:
        current_frame = 0
        playing = False
        continue

    # Draw info overlay
    display = frame.copy()
    current_time = current_frame / fps

    # Background bar at top
    cv2.rectangle(display, (0, 0), (width, 80), (30, 30, 30), -1)

    # Progress bar at bottom
    cv2.rectangle(display, (0, height-20), (width, height), (30, 30, 30), -1)
    progress = int((current_frame / total_frames) * width)
    cv2.rectangle(display, (0, height-20), (progress, height), (0, 200, 100), -1)

    # Mark start point on progress bar
    if start_frame is not None:
        start_x = int((start_frame / total_frames) * width)
        cv2.rectangle(display, (start_x-2, height-20), (start_x+2, height), (0, 255, 255), -1)

    # Top info text
    status = "PLAYING" if playing else "PAUSED"
    speed_text = f"Speed: {speed:.1f}x"
    time_text = f"Time: {current_time:.2f}s / {duration:.1f}s"
    frame_text = f"Frame: {current_frame}/{total_frames}"
    clips_text = f"Saved clips: {len(saved_clips)}"

    cv2.putText(display, status, (10, 22), cv2.FONT_HERSHEY_SIMPLEX, 0.6, (0, 255, 100), 2)
    cv2.putText(display, speed_text, (180, 22), cv2.FONT_HERSHEY_SIMPLEX, 0.6, (255, 255, 255), 1)
    cv2.putText(display, time_text, (10, 50), cv2.FONT_HERSHEY_SIMPLEX, 0.6, (255, 255, 255), 1)
    cv2.putText(display, frame_text, (300, 50), cv2.FONT_HERSHEY_SIMPLEX, 0.6, (200, 200, 200), 1)
    cv2.putText(display, clips_text, (550, 22), cv2.FONT_HERSHEY_SIMPLEX, 0.6, (0, 220, 255), 2)

    # Show start marker
    if start_frame is not None:
        start_time_val = start_frame / fps
        start_label = f"START: {start_time_val:.2f}s"
        cv2.putText(display, start_label, (550, 50), cv2.FONT_HERSHEY_SIMPLEX, 0.6, (0, 255, 255), 2)

    # Controls reminder at bottom left
    cv2.putText(display, "S=Start  E=End+Save  Z=Undo  SPACE=Play/Pause  Q=Quit", 
                (5, height-25), cv2.FONT_HERSHEY_SIMPLEX, 0.4, (200, 200, 200), 1)

    cv2.namedWindow("Video Cutter — Manual", cv2.WINDOW_NORMAL)
    cv2.resizeWindow("Video Cutter — Manual", 1920, 1080)
    cv2.imshow("Video Cutter — Manual", display)

    # Wait time based on speed
    wait_ms = max(1, int((1000 / fps) / speed))
    key = cv2.waitKey(wait_ms if playing else 30) & 0xFF

    # SPACE = play/pause
    if key == ord(' '):
        playing = not playing
        print(f"  {'PLAYING' if playing else 'PAUSED'} at {current_time:.2f}s")

    # S = set start
    elif key == ord('s'):
        start_frame = current_frame
        print(f"  🟡 START set at {current_time:.2f}s (frame {current_frame})")

    # E = set end and save
    elif key == ord('e'):
        if start_frame is None:
            print(f"  ⚠️  Set START first by pressing S!")
        elif current_frame <= start_frame:
            print(f"  ⚠️  END must be after START!")
        else:
            end_time_val = current_frame / fps
            clip_duration = (current_frame - start_frame) / fps
            print(f"  🟢 END set at {end_time_val:.2f}s — Duration: {clip_duration:.2f}s")
            save_clip(start_frame, current_frame)
            start_frame = None

    # Z = undo
    elif key == ord('z'):
        undo_last()

    # F = speed up
    elif key == ord('f'):
        speed = min(speed + 0.25, 4.0)
        print(f"  ⚡ Speed: {speed:.2f}x")

    # D = speed down
    elif key == ord('d'):
        speed = max(speed - 0.25, 0.25)
        print(f"  🐢 Speed: {speed:.2f}x")

    # A = step back 1 frame
    elif key == ord('a'):
        playing = False
        current_frame = max(0, current_frame - 1)

    # G = step forward 1 frame
    elif key == ord('g'):
        playing = False
        current_frame = min(total_frames - 1, current_frame + 1)

    # J = rewind 2 seconds
    elif key == ord('j'):
        current_frame = max(0, current_frame - int(2 * fps))
        playing = False
        print(f"  ⏪ Rewound to {current_frame/fps:.2f}s")

    # L = forward 2 seconds
    elif key == ord('l'):
        current_frame = min(total_frames - 1, current_frame + int(2 * fps))
        playing = False
        print(f"  ⏩ Forwarded to {current_frame/fps:.2f}s")

    # T = jump to specific time
    elif key == ord('t'):
        playing = False
        user_input = input(f"\n  ⏱️  Jump to (seconds like '45' or mm:ss like '1:23'): ").strip()
        try:
            if ':' in user_input:
                mins, secs = user_input.split(':')
                target_seconds = int(mins) * 60 + float(secs)
            else:
                target_seconds = float(user_input)
            target_frame = int(target_seconds * fps)
            if 0 <= target_frame < total_frames:
                current_frame = target_frame
                print(f"  ⏩ Jumped to {target_seconds:.2f}s (frame {current_frame})")
            else:
                print(f"  ⚠️  Time out of range (0 to {duration:.1f}s)")
        except ValueError:
            print(f"  ⚠️  Invalid input: '{user_input}'")

    # Q = quit
    elif key == ord('q'):
        break

    # Advance frame if playing
    if playing:
        step = max(1, int(speed))
        current_frame += step
        if current_frame >= total_frames:
            current_frame = 0
            playing = False
            print(f"  ⏹ Reached end of video")

cap.release()
cv2.destroyAllWindows()

print(f"\n{'='*50}")
print(f"✅ DONE! Summary:")
print(f"   Sign: {SIGN_NAME}")
print(f"   Participant: {PARTICIPANT_CODE}")
print(f"   Total clips saved: {len(saved_clips)}")
print(f"   Output folder: {OUTPUT_FOLDER}/")
if saved_clips:
    print(f"\n   Saved files:")
    for clip in saved_clips:
        print(f"   - {os.path.basename(clip)}")
print(f"{'='*50}\n")