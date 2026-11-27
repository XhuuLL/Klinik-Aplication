import struct, math, os

# Generate a simple bell chime WAV file
sample_rate = 44100
duration = 0.8  # seconds
num_samples = int(sample_rate * duration)

# Bell: two sine tones with exponential decay
samples = []
for i in range(num_samples):
    t = i / sample_rate
    # Main tone 880 Hz + harmonic 1320 Hz
    decay = math.exp(-t * 5)
    val = 0.6 * math.sin(2 * math.pi * 880 * t) * decay
    val += 0.3 * math.sin(2 * math.pi * 1320 * t) * decay * math.exp(-t * 2)
    val += 0.1 * math.sin(2 * math.pi * 2640 * t) * decay * math.exp(-t * 4)
    samples.append(max(-1.0, min(1.0, val)))

# Convert to 16-bit PCM
pcm_data = b''.join(struct.pack('<h', int(s * 32767)) for s in samples)

# Write WAV
out = os.path.join(os.path.dirname(os.path.abspath(__file__)), 'bell.wav')
with open(out, 'wb') as f:
    data_size = len(pcm_data)
    f.write(b'RIFF')
    f.write(struct.pack('<I', 36 + data_size))
    f.write(b'WAVE')
    f.write(b'fmt ')
    f.write(struct.pack('<I', 16))  # chunk size
    f.write(struct.pack('<H', 1))   # PCM
    f.write(struct.pack('<H', 1))   # mono
    f.write(struct.pack('<I', sample_rate))
    f.write(struct.pack('<I', sample_rate * 2))  # byte rate
    f.write(struct.pack('<H', 2))   # block align
    f.write(struct.pack('<H', 16))  # bits per sample
    f.write(b'data')
    f.write(struct.pack('<I', data_size))
    f.write(pcm_data)

print(f'Created bell.wav ({data_size} bytes audio, {os.path.getsize(out)} bytes file)')
