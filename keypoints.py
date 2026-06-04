import numpy as np
import os

folder_path = r"C:\THESIS\Thesis_system\dataset\keypoints\ASL\ALWAYS"

for file in os.listdir(folder_path):
    if file.endswith(".npy"):
        file_path = os.path.join(folder_path, file)

        try:
            data = np.load(file_path)

            print(f"\nFile: {file}")
            print("Shape:", data.shape)
            print("First 2 rows:")
            print(data[:2])

            # quick check for too many zeros
            zero_count = np.sum(data == 0)
            total_count = data.size

            print(f"Zeros: {zero_count}/{total_count}")

        except Exception as e:
            print(f"Error loading {file}: {e}")