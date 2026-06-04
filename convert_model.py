import numpy as np
import tensorflow as tf

MODEL_DIR = r"C:\THESIS\Thesis_system\ASL_MODEL"

print("Loading Keras model...")
model = tf.keras.models.load_model(f"{MODEL_DIR}/asl_model.keras")
print(f"  Input  shape : {model.input_shape}")
print(f"  Output shape : {model.output_shape}")

# ── Convert to TFLite (float32, no quantization) ────────────────────────────
print("\nConverting to TFLite...")
converter = tf.lite.TFLiteConverter.from_keras_model(model)
tflite_model = converter.convert()

tflite_path = f"{MODEL_DIR}/asl_model.tflite"
with open(tflite_path, "wb") as f:
    f.write(tflite_model)
print(f"  Saved : {tflite_path}  ({len(tflite_model) // 1024} KB)")

# ── Verify ───────────────────────────────────────────────────────────────────
interpreter = tf.lite.Interpreter(model_path=tflite_path)
interpreter.allocate_tensors()
inp = interpreter.get_input_details()[0]
out = interpreter.get_output_details()[0]
print(f"  Input  : shape={inp['shape']}  dtype={inp['dtype']}")
print(f"  Output : shape={out['shape']}  dtype={out['dtype']}")

# ── Convert class labels ─────────────────────────────────────────────────────
print("\nConverting class labels...")
classes = np.load(f"{MODEL_DIR}/asl_classes.npy", allow_pickle=True)
print(f"  Classes ({len(classes)}) : {list(classes)}")

txt_path = f"{MODEL_DIR}/asl_classes.txt"
with open(txt_path, "w") as f:
    f.write("\n".join(str(c) for c in classes))
print(f"  Saved : {txt_path}")

print("\nDone. Copy these to your Flutter assets:")
print(f"  {tflite_path}")
print(f"  {txt_path}")
