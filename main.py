import os
import pickle
import numpy as np
import tensorflow as tf
import tensorflow_text as text
from flask import Flask, request, jsonify
from flask_cors import CORS
from tensorflow.keras.models import load_model

app = Flask(__name__)
CORS(app)  # Allow Flutter to access this API

# --- Load Model Strategy ---
print("Initializing PlagiaShield Backend...")

# Hugging Face file structure allows simpler paths
BASE_DIR = os.path.dirname(os.path.abspath(__file__))

# Adjust paths based on how you uploaded the folder
# Option 1: functions/models/...
MODEL_PATH = os.path.join(BASE_DIR, "functions", "models", "plagiarism_model_v9_multilingual.keras")
TOKENIZER_PATH = os.path.join(BASE_DIR, "functions", "models", "tokenizer_v9_multilingual.pkl")

# Option 2: Direct models folder (Fallback)
if not os.path.exists(MODEL_PATH):
    MODEL_PATH = os.path.join(BASE_DIR, "models", "plagiarism_model_v9_multilingual.keras")
    TOKENIZER_PATH = os.path.join(BASE_DIR, "models", "tokenizer_v9_multilingual.pkl")

model = None
tokenizer = None

try:
    if os.path.exists(MODEL_PATH) and os.path.exists(TOKENIZER_PATH):
        print(f"Loading model from: {MODEL_PATH}")
        model = load_model(MODEL_PATH)
        
        print(f"Loading tokenizer from: {TOKENIZER_PATH}")
        with open(TOKENIZER_PATH, "rb") as f:
            tokenizer = pickle.load(f)
        print("✅ Model loaded successfully!")
    else:
        print(f"❌ Error: Files not found at {MODEL_PATH}")
        print("Please check your file structure in the Files tab.")

except Exception as e:
    print(f"❌ Error loading model: {e}")

# --- Logic ---
def predict_plagiarism(text_input):
    if not model or not tokenizer:
        raise ValueError("Model is not loaded. Check server logs.")
    
    # Preprocess
    seq = tokenizer.texts_to_sequences([text_input])
    padded = tf.keras.preprocessing.sequence.pad_sequences(seq, maxlen=150)
    
    # Predict
    prediction = model.predict(padded)
    return float(prediction[0][0])

@app.route('/', methods=['GET'])
def home():
    return jsonify({
        "status": "Running",
        "platform": "Hugging Face Spaces",
        "model_loaded": model is not None
    })

@app.route('/predict', methods=['POST'])
def predict():
    try:
        data = request.get_json()
        text_input = data.get('text')

        if not text_input:
            return jsonify({'error': 'No text provided'}), 400

        score = predict_plagiarism(text_input)
        is_plagiarized = score >= 0.5

        return jsonify({
            'plagiarism_score': score,
            'is_plagiarized': is_plagiarized,
            'message': 'Plagiarism detected' if is_plagiarized else 'Original content'
        })

    except Exception as e:
        return jsonify({'error': str(e)}), 500

if __name__ == '__main__':
    # Hugging Face runs on port 7860 by default
    app.run(host='0.0.0.0', port=7860)