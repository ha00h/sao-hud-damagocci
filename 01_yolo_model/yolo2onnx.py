import sys
from ultralytics import YOLO

print("Loading YOLO model...")
model = YOLO("yolo26n.pt")
print("Exporting model to ONNX...")
model.export(format="onnx")
print("Export finished successfully!")
