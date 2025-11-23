# Use standard Python image (Lightweight)
FROM python:3.9-slim

# Set working directory
WORKDIR /app

# Copy requirements first to cache dependencies
COPY requirements.txt .

# Install dependencies
# We use --no-cache-dir to keep the image small
RUN pip install --no-cache-dir -r requirements.txt

# Copy the rest of the application
COPY . .

# Create a specialized user so we don't run as root (Security requirement of HF)
RUN useradd -m -u 1000 user
USER user
ENV HOME=/home/user \
	PATH=/home/user/.local/bin:$PATH

# Expose port 7860 (This is REQUIRED by Hugging Face)
EXPOSE 7860

# Command to run the app using Gunicorn
# Timeout set to 120 seconds for slow model loading
CMD ["gunicorn", "-b", "0.0.0.0:7860", "--timeout", "120", "main:app"]