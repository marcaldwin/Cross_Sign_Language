import json
import os
import tempfile
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from urllib.parse import parse_qs, urlparse

import cv2
import mediapipe as mp
import numpy as np
import tensorflow as tf


ROOT = os.path.dirname(os.path.abspath(__file__))
MODEL_PATHS = {
    "ASL": os.path.join(ROOT, "Mobile", "assets", "models", "asl_model.tflite"),
    "FSL": os.path.join(ROOT, "Mobile", "assets", "models", "fsl_model.tflite"),
}
CLASS_PATHS = {
    "ASL": os.path.join(ROOT, "Mobile", "assets", "models", "asl_classes.txt"),
    "FSL": os.path.join(ROOT, "Mobile", "assets", "models", "fsl_classes.txt"),
}

SEQUENCE_LENGTH = 64
NUM_FEATURES = 258

mp_pose = mp.solutions.pose
mp_hands = mp.solutions.hands


def load_classes(path):
    with open(path, "r", encoding="utf-8") as f:
        return [line.strip() for line in f if line.strip()]


class TFLiteModel:
    def __init__(self, model_path, class_path):
        self.classes = load_classes(class_path)
        self.interpreter = tf.lite.Interpreter(model_path=model_path)
        self.interpreter.allocate_tensors()
        self.input_details = self.interpreter.get_input_details()
        self.output_details = self.interpreter.get_output_details()

    def predict(self, sequence):
        input_data = sequence.astype(np.float32)[np.newaxis, :, :]
        self.interpreter.set_tensor(self.input_details[0]["index"], input_data)
        self.interpreter.invoke()
        probs = self.interpreter.get_tensor(self.output_details[0]["index"])[0]
        order = np.argsort(probs)[::-1]
        top3 = [
            {"label": self.classes[i], "confidence": float(probs[i])}
            for i in order[:3]
        ]
        return top3


MODELS = {
    lang: TFLiteModel(MODEL_PATHS[lang], CLASS_PATHS[lang])
    for lang in MODEL_PATHS
}


def extract_keypoints(pose_results, left_hand_lm, right_hand_lm):
    if pose_results and pose_results.pose_landmarks:
        pose = np.array(
            [[lm.x, lm.y, lm.z, lm.visibility]
             for lm in pose_results.pose_landmarks.landmark],
            dtype=np.float32,
        ).flatten()
    else:
        pose = np.zeros(33 * 4, dtype=np.float32)

    if left_hand_lm:
        left_hand = np.array(
            [[lm.x, lm.y, lm.z] for lm in left_hand_lm.landmark],
            dtype=np.float32,
        ).flatten()
    else:
        left_hand = np.zeros(21 * 3, dtype=np.float32)

    if right_hand_lm:
        right_hand = np.array(
            [[lm.x, lm.y, lm.z] for lm in right_hand_lm.landmark],
            dtype=np.float32,
        ).flatten()
    else:
        right_hand = np.zeros(21 * 3, dtype=np.float32)

    return np.concatenate([pose, left_hand, right_hand])


def normalize_keypoints(sequence):
    normalized = []
    for frame in sequence:
        pose = frame[:132].reshape(33, 4)
        left_shoulder = pose[11, :2]
        right_shoulder = pose[12, :2]
        center_x = (left_shoulder[0] + right_shoulder[0]) / 2
        center_y = (left_shoulder[1] + right_shoulder[1]) / 2
        shoulder_width = np.linalg.norm(right_shoulder - left_shoulder)
        if shoulder_width < 0.01:
            shoulder_width = 0.01

        norm_pose = pose.copy()
        norm_pose[:, 0] = (pose[:, 0] - center_x) / shoulder_width
        norm_pose[:, 1] = (pose[:, 1] - center_y) / shoulder_width

        left_hand = frame[132:195].reshape(21, 3)
        right_hand = frame[195:258].reshape(21, 3)
        norm_left = left_hand.copy()
        norm_right = right_hand.copy()

        if np.any(left_hand != 0):
            norm_left[:, 0] = (left_hand[:, 0] - center_x) / shoulder_width
            norm_left[:, 1] = (left_hand[:, 1] - center_y) / shoulder_width
        if np.any(right_hand != 0):
            norm_right[:, 0] = (right_hand[:, 0] - center_x) / shoulder_width
            norm_right[:, 1] = (right_hand[:, 1] - center_y) / shoulder_width

        normalized.append(np.concatenate([
            norm_pose.flatten(),
            norm_left.flatten(),
            norm_right.flatten(),
        ]))
    return np.array(normalized, dtype=np.float32)


def smooth_sequence(sequence, window=3):
    smoothed = np.copy(sequence)
    for i in range(1, len(sequence) - 1):
        smoothed[i] = np.mean(sequence[max(0, i - window):i + window], axis=0)
    return smoothed


def pad_or_trim(sequence, target_length):
    if len(sequence) >= target_length:
        return sequence[:target_length]
    padding = np.tile(sequence[-1], (target_length - len(sequence), 1))
    return np.vstack([sequence, padding])


def sample_frames(frames, target_length):
    if len(frames) <= target_length:
        return frames
    last = len(frames) - 1
    return [frames[round(i * last / (target_length - 1))] for i in range(target_length)]


def process_video(video_path):
    cap = cv2.VideoCapture(video_path)
    if not cap.isOpened():
        raise RuntimeError("Could not open uploaded video")

    frames = []
    while True:
        ok, frame = cap.read()
        if not ok:
            break
        frames.append(frame)
    cap.release()

    if not frames:
        raise RuntimeError("Uploaded video has no frames")

    frames = sample_frames(frames, SEQUENCE_LENGTH)
    keypoints = []
    pose_count = 0
    left_count = 0
    right_count = 0

    with mp_pose.Pose(min_detection_confidence=0.5,
                      min_tracking_confidence=0.5) as pose, \
         mp_hands.Hands(min_detection_confidence=0.5,
                        min_tracking_confidence=0.5,
                        max_num_hands=2) as hands:
        for frame in frames:
            image = cv2.cvtColor(frame, cv2.COLOR_BGR2RGB)
            image.flags.writeable = False
            pose_results = pose.process(image)
            hand_results = hands.process(image)

            left_hand_lm = None
            right_hand_lm = None
            if hand_results.multi_hand_landmarks and hand_results.multi_handedness:
                for idx, handedness in enumerate(hand_results.multi_handedness):
                    label = handedness.classification[0].label
                    if label == "Left" and left_hand_lm is None:
                        left_hand_lm = hand_results.multi_hand_landmarks[idx]
                    elif label == "Right" and right_hand_lm is None:
                        right_hand_lm = hand_results.multi_hand_landmarks[idx]

            if pose_results and pose_results.pose_landmarks:
                pose_count += 1
            if left_hand_lm is not None:
                left_count += 1
            if right_hand_lm is not None:
                right_count += 1
            keypoints.append(extract_keypoints(pose_results, left_hand_lm, right_hand_lm))

    sequence = np.array(keypoints, dtype=np.float32)
    sequence = normalize_keypoints(sequence)
    sequence = smooth_sequence(sequence)
    sequence = pad_or_trim(sequence, SEQUENCE_LENGTH)
    return sequence, {
        "frames": len(frames),
        "pose": pose_count,
        "left": left_count,
        "right": right_count,
    }


def nv21_to_bgr(nv21, width, height, rotation):
    yuv = np.frombuffer(nv21, dtype=np.uint8).reshape((height * 3 // 2, width))
    frame = cv2.cvtColor(yuv, cv2.COLOR_YUV2BGR_NV21)
    if rotation == 90:
        frame = cv2.rotate(frame, cv2.ROTATE_90_CLOCKWISE)
    elif rotation == 180:
        frame = cv2.rotate(frame, cv2.ROTATE_180)
    elif rotation == 270:
        frame = cv2.rotate(frame, cv2.ROTATE_90_COUNTERCLOCKWISE)
    return frame


def process_bgr_frames(frames):
    if not frames:
        raise RuntimeError("No raw frames uploaded")

    frames = sample_frames(frames, SEQUENCE_LENGTH)
    keypoints = []
    pose_count = 0
    left_count = 0
    right_count = 0

    with mp_pose.Pose(min_detection_confidence=0.5,
                      min_tracking_confidence=0.5) as pose, \
         mp_hands.Hands(min_detection_confidence=0.5,
                        min_tracking_confidence=0.5,
                        max_num_hands=2) as hands:
        for frame in frames:
            image = cv2.cvtColor(frame, cv2.COLOR_BGR2RGB)
            image.flags.writeable = False
            pose_results = pose.process(image)
            hand_results = hands.process(image)

            left_hand_lm = None
            right_hand_lm = None
            if hand_results.multi_hand_landmarks and hand_results.multi_handedness:
                for idx, handedness in enumerate(hand_results.multi_handedness):
                    label = handedness.classification[0].label
                    if label == "Left" and left_hand_lm is None:
                        left_hand_lm = hand_results.multi_hand_landmarks[idx]
                    elif label == "Right" and right_hand_lm is None:
                        right_hand_lm = hand_results.multi_hand_landmarks[idx]

            if pose_results and pose_results.pose_landmarks:
                pose_count += 1
            if left_hand_lm is not None:
                left_count += 1
            if right_hand_lm is not None:
                right_count += 1
            keypoints.append(extract_keypoints(pose_results, left_hand_lm, right_hand_lm))

    sequence = np.array(keypoints, dtype=np.float32)
    raw_sequence = sequence.copy()
    sequence = normalize_keypoints(sequence)
    sequence = smooth_sequence(sequence)
    sequence = pad_or_trim(sequence, SEQUENCE_LENGTH)
    return sequence, raw_sequence, {
        "frames": len(frames),
        "pose": pose_count,
        "left": left_count,
        "right": right_count,
    }


class Handler(BaseHTTPRequestHandler):
    def do_GET(self):
        if self.path != "/health":
            self.send_error(404)
            return
        self._send_json({"ok": True})

    def do_POST(self):
        parsed = urlparse(self.path)
        if parsed.path == "/predict_raw":
            self._handle_predict_raw(parsed)
            return

        if parsed.path != "/predict":
            self.send_error(404)
            return

        language = parse_qs(parsed.query).get("language", ["ASL"])[0].upper()
        if language not in MODELS:
            self.send_error(400, "Unsupported language")
            return

        length = int(self.headers.get("Content-Length", "0"))
        if length <= 0:
            self.send_error(400, "Empty request body")
            return

        suffix = ".mp4"
        fd, path = tempfile.mkstemp(suffix=suffix)
        try:
            with os.fdopen(fd, "wb") as f:
                f.write(self.rfile.read(length))

            sequence, stats = process_video(path)
            top3 = MODELS[language].predict(sequence)
            self._send_json({
                "label": top3[0]["label"],
                "confidence": top3[0]["confidence"],
                "top3": top3,
                "stats": stats,
            })
        except Exception as exc:
            self._send_json({"error": str(exc)}, status=500)
        finally:
            try:
                os.remove(path)
            except OSError:
                pass

    def _handle_predict_raw(self, parsed):
        language = parse_qs(parsed.query).get("language", ["ASL"])[0].upper()
        if language not in MODELS:
            self.send_error(400, "Unsupported language")
            return

        try:
            width = int(self.headers["X-Width"])
            height = int(self.headers["X-Height"])
            rotation = int(self.headers.get("X-Rotation", "0"))
            frame_count = int(self.headers["X-Frame-Count"])
        except Exception:
            self.send_error(400, "Missing raw frame headers")
            return

        frame_size = width * height * 3 // 2
        length = int(self.headers.get("Content-Length", "0"))
        body = self.rfile.read(length)
        expected = frame_size * frame_count
        if len(body) < expected:
            self._send_json({
                "error": f"Raw upload too small: got {len(body)}, expected {expected}"
            }, status=400)
            return

        try:
            frames = []
            for i in range(frame_count):
                start = i * frame_size
                end = start + frame_size
                frames.append(nv21_to_bgr(body[start:end], width, height, rotation))

            sequence, raw_sequence, stats = process_bgr_frames(frames)
            os.makedirs(os.path.join(ROOT, "debug_mobile_keypoints"), exist_ok=True)
            np.save(os.path.join(ROOT, "debug_mobile_keypoints", "last_raw.npy"), raw_sequence)
            np.save(os.path.join(ROOT, "debug_mobile_keypoints", "last_model_input.npy"), sequence)

            top3 = MODELS[language].predict(sequence)
            print(f"{language} raw prediction: {top3[0]['label']} "
                  f"{top3[0]['confidence'] * 100:.1f}% stats={stats}")
            self._send_json({
                "label": top3[0]["label"],
                "confidence": top3[0]["confidence"],
                "top3": top3,
                "stats": stats,
            })
        except Exception as exc:
            self._send_json({"error": str(exc)}, status=500)

    def _send_json(self, payload, status=200):
        data = json.dumps(payload).encode("utf-8")
        self.send_response(status)
        self.send_header("Content-Type", "application/json")
        self.send_header("Content-Length", str(len(data)))
        self.end_headers()
        self.wfile.write(data)


def main():
    host = "0.0.0.0"
    port = 8000
    print(f"Python inference server listening on http://{host}:{port}")
    print("Phone URL example: http://192.168.254.100:8000")
    ThreadingHTTPServer((host, port), Handler).serve_forever()


if __name__ == "__main__":
    main()
