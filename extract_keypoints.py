import cv2
import mediapipe as mp
import numpy as np
import os

# ============================================================
# SETTINGS — Edit these
# ============================================================
CLIPS_FOLDER = r"C:\THESIS\Thesis_system\dataset\cut_clips"
KEYPOINTS_FOLDER = r"C:\THESIS\Thesis_system\dataset\keypoints"
ONLY_LANGUAGE = None    # e.g. "ASL" or "FSL" — None = all languages
ONLY_SIGN = None          # e.g. "FINE" or ["FINE", "HELLO"] — None = all signs
# ============================================================

from mediapipe import solutions
mp_pose = solutions.pose
mp_hands = solutions.hands
mp_face_mesh = solutions.face_mesh
mp_drawing = solutions.drawing_utils

# Face mesh connections for outline, eyes, eyebrows, nose, mouth
FACE_OVAL = mp_face_mesh.FACEMESH_FACE_OVAL
FACE_LEFT_EYE = mp_face_mesh.FACEMESH_LEFT_EYE
FACE_RIGHT_EYE = mp_face_mesh.FACEMESH_RIGHT_EYE
FACE_LEFT_EYEBROW = mp_face_mesh.FACEMESH_LEFT_EYEBROW
FACE_RIGHT_EYEBROW = mp_face_mesh.FACEMESH_RIGHT_EYEBROW
FACE_LIPS = mp_face_mesh.FACEMESH_LIPS
FACE_NOSE = mp_face_mesh.FACEMESH_NOSE


def extract_keypoints(pose_results, left_hand_lm, right_hand_lm):
    # Pose (33 x 4 = 132)
    if pose_results and pose_results.pose_landmarks:
        pose = np.array([[lm.x, lm.y, lm.z, lm.visibility]
                         for lm in pose_results.pose_landmarks.landmark]).flatten()
    else:
        pose = np.zeros(33 * 4)

    # Left hand (21 x 3 = 63)
    if left_hand_lm:
        left_hand = np.array([[lm.x, lm.y, lm.z]
                              for lm in left_hand_lm.landmark]).flatten()
    else:
        left_hand = np.zeros(21 * 3)

    # Right hand (21 x 3 = 63)
    if right_hand_lm:
        right_hand = np.array([[lm.x, lm.y, lm.z]
                               for lm in right_hand_lm.landmark]).flatten()
    else:
        right_hand = np.zeros(21 * 3)

    return np.concatenate([pose, left_hand, right_hand])


def draw_face_mesh_connections(black, face_landmarks, connections, h, w, color, thickness=1):
    """Draw specific face mesh connections"""
    for connection in connections:
        start_idx = connection[0]
        end_idx = connection[1]
        start_lm = face_landmarks.landmark[start_idx]
        end_lm = face_landmarks.landmark[end_idx]
        x1 = int(start_lm.x * w)
        y1 = int(start_lm.y * h)
        x2 = int(end_lm.x * w)
        y2 = int(end_lm.y * h)
        cv2.line(black, (x1, y1), (x2, y2), color, thickness)


PURPLE = (205, 111, 124)  # BGR for #7C6FCD — matches mobile app skeleton color


def draw_skeleton(black, pose_results, hand_results, face_results):
    h, w, _ = black.shape

    # Draw face mesh
    if face_results and face_results.multi_face_landmarks:
        for face_landmarks in face_results.multi_face_landmarks:
            draw_face_mesh_connections(black, face_landmarks, FACE_OVAL, h, w, PURPLE, 2)
            draw_face_mesh_connections(black, face_landmarks, FACE_LEFT_EYE, h, w, PURPLE, 1)
            draw_face_mesh_connections(black, face_landmarks, FACE_RIGHT_EYE, h, w, PURPLE, 1)
            draw_face_mesh_connections(black, face_landmarks, FACE_LEFT_EYEBROW, h, w, PURPLE, 1)
            draw_face_mesh_connections(black, face_landmarks, FACE_RIGHT_EYEBROW, h, w, PURPLE, 1)
            draw_face_mesh_connections(black, face_landmarks, FACE_LIPS, h, w, PURPLE, 1)

    # Draw body skeleton — skip face area (landmarks 0-10)
    if pose_results and pose_results.pose_landmarks:
        body_connections = [
            c for c in mp_pose.POSE_CONNECTIONS
            if c[0] > 10 and c[1] > 10
        ]
        landmarks = pose_results.pose_landmarks.landmark
        for connection in body_connections:
            start_lm = landmarks[connection[0]]
            end_lm = landmarks[connection[1]]
            x1 = int(start_lm.x * w)
            y1 = int(start_lm.y * h)
            x2 = int(end_lm.x * w)
            y2 = int(end_lm.y * h)
            cv2.line(black, (x1, y1), (x2, y2), PURPLE, 2)
            cv2.circle(black, (x1, y1), 4, PURPLE, -1)
            cv2.circle(black, (x2, y2), 4, PURPLE, -1)

    HAND_COLOR = (205, 111, 124)  # BGR equivalent of mobile app purple #7C6FCD

    if hand_results and hand_results.multi_hand_landmarks:
        for hand_lm in hand_results.multi_hand_landmarks:
            for connection in mp_hands.HAND_CONNECTIONS:
                start_idx = connection[0]
                end_idx = connection[1]
                start_lm = hand_lm.landmark[start_idx]
                end_lm = hand_lm.landmark[end_idx]
                x1 = int(start_lm.x * w)
                y1 = int(start_lm.y * h)
                x2 = int(end_lm.x * w)
                y2 = int(end_lm.y * h)
                cv2.line(black, (x1, y1), (x2, y2), HAND_COLOR, 2)
                cv2.circle(black, (x1, y1), 4, HAND_COLOR, -1)
                cv2.circle(black, (x2, y2), 4, HAND_COLOR, -1)

    return black


def process_video(video_path, output_path, visualize=True):
    cap = cv2.VideoCapture(video_path)

    if not cap.isOpened():
        print(f"  Cannot open: {video_path}")
        return False

    keypoint_sequence = []
    frame_count = 0
    detected_frames = 0

    with mp_pose.Pose(min_detection_confidence=0.5, min_tracking_confidence=0.5) as pose, \
         mp_hands.Hands(min_detection_confidence=0.5, min_tracking_confidence=0.5, max_num_hands=2) as hands, \
         mp_face_mesh.FaceMesh(min_detection_confidence=0.5, min_tracking_confidence=0.5, max_num_faces=1) as face_mesh:

        while True:
            ret, frame = cap.read()
            if not ret:
                break

            frame_count += 1
            image = cv2.cvtColor(frame, cv2.COLOR_BGR2RGB)
            image.flags.writeable = False

            pose_results = pose.process(image)
            hand_results = hands.process(image)
            face_results = face_mesh.process(image)

            image.flags.writeable = True
            image = cv2.cvtColor(image, cv2.COLOR_RGB2BGR)

            # Separate left and right hands
            left_hand_lm = None
            right_hand_lm = None
            if hand_results.multi_hand_landmarks and hand_results.multi_handedness:
                for idx, handedness in enumerate(hand_results.multi_handedness):
                    label = handedness.classification[0].label
                    if label == "Left" and left_hand_lm is None:
                        left_hand_lm = hand_results.multi_hand_landmarks[idx]
                    elif label == "Right" and right_hand_lm is None:
                        right_hand_lm = hand_results.multi_hand_landmarks[idx]

            hands_detected = hand_results.multi_hand_landmarks is not None
            if hands_detected:
                detected_frames += 1

            keypoints = extract_keypoints(pose_results, left_hand_lm, right_hand_lm)
            keypoint_sequence.append(keypoints)

            if visualize:
                black = image.copy()
                skeleton = draw_skeleton(black, pose_results, hand_results, face_results)

                status = "HANDS DETECTED" if hands_detected else "NO HANDS"
                color_text = (0, 255, 0) if hands_detected else (0, 0, 255)
                cv2.putText(skeleton, status, (10, 30),
                           cv2.FONT_HERSHEY_SIMPLEX, 0.7, color_text, 2)
                cv2.putText(skeleton, f"Frame: {frame_count}", (10, 60),
                           cv2.FONT_HERSHEY_SIMPLEX, 0.5, (255, 255, 255), 1)
                cv2.putText(skeleton, os.path.basename(video_path), (10, 90),
                           cv2.FONT_HERSHEY_SIMPLEX, 0.4, (200, 200, 200), 1)

                cv2.namedWindow("Keypoint Extraction", cv2.WINDOW_NORMAL)
                cv2.resizeWindow("Keypoint Extraction", 640, 480)
                cv2.imshow("Keypoint Extraction", skeleton)

                if cv2.waitKey(1) & 0xFF == ord('q'):
                    break

    cap.release()

    keypoint_array = np.array(keypoint_sequence)
    np.save(output_path, keypoint_array)

    detection_rate = (detected_frames / frame_count * 100) if frame_count > 0 else 0

    print(f"  OK  {os.path.basename(video_path)}")
    print(f"      Frames: {frame_count} | Hands: {detected_frames} ({detection_rate:.1f}%)")
    print(f"      Shape: {keypoint_array.shape} | Saved: {os.path.basename(output_path)}")

    if detection_rate < 50:
        print(f"      WARNING: LOW DETECTION - consider rerecording!")

    return True


def process_all():
    print(f"\n{'='*60}")
    print(f"KEYPOINT EXTRACTION")
    print(f"{'='*60}")

    total_processed = 0
    total_failed = 0

    lang_folders = [f for f in os.listdir(CLIPS_FOLDER)
                    if os.path.isdir(os.path.join(CLIPS_FOLDER, f))]

    if ONLY_LANGUAGE:
        lang_folders = [f for f in lang_folders if f == ONLY_LANGUAGE]

    if not lang_folders:
        print(f"No matching language folders in {CLIPS_FOLDER}")
        return

    sign_filter = None
    if ONLY_SIGN is not None:
        sign_filter = [ONLY_SIGN] if isinstance(ONLY_SIGN, str) else list(ONLY_SIGN)

    print(f"Found language folders: {lang_folders}")
    if sign_filter:
        print(f"Sign filter: {sign_filter}")
    print()

    for lang_name in lang_folders:
        lang_clip_folder = os.path.join(CLIPS_FOLDER, lang_name)
        lang_keypoint_folder = os.path.join(KEYPOINTS_FOLDER, lang_name)

        sign_folders = [f for f in os.listdir(lang_clip_folder)
                        if os.path.isdir(os.path.join(lang_clip_folder, f))]

        if sign_filter:
            sign_folders = [s for s in sign_folders if s in sign_filter]

        print(f"\n[{lang_name}] Processing {len(sign_folders)} sign folder(s): {sign_folders}")

        for sign_name in sign_folders:
            sign_clip_folder = os.path.join(lang_clip_folder, sign_name)
            sign_keypoint_folder = os.path.join(lang_keypoint_folder, sign_name)
            os.makedirs(sign_keypoint_folder, exist_ok=True)

            video_files = [f for f in os.listdir(sign_clip_folder)
                           if f.endswith(('.mp4', '.avi', '.mov'))]

            print(f"\n  Sign: {lang_name}/{sign_name} ({len(video_files)} clips)")
            print(f"  " + "-" * 40)

            for video_file in sorted(video_files):
                video_path = os.path.join(sign_clip_folder, video_file)
                output_name = os.path.splitext(video_file)[0] + ".npy"
                output_path = os.path.join(sign_keypoint_folder, output_name)

                if os.path.exists(output_path):
                    print(f"    SKIP (already done): {video_file}")
                    total_processed += 1
                    continue

                success = process_video(video_path, output_path, visualize=True)
                if success:
                    total_processed += 1
                else:
                    total_failed += 1

    cv2.destroyAllWindows()

    print(f"\n{'='*60}")
    print(f"DONE!")
    print(f"  Total processed: {total_processed}")
    print(f"  Total failed: {total_failed}")
    print(f"  Keypoints saved to: {KEYPOINTS_FOLDER}")
    print(f"{'='*60}\n")


if __name__ == "__main__":
    process_all()