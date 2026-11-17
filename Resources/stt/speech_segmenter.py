"""用连续的人声概率切分 16 kHz PCM，保持字幕实时输出。"""

from collections import deque
from pathlib import Path

import numpy as np

SAMPLE_RATE = 16000
# Silero 的 16 kHz 流式输入窗口（32 ms）。
FRAME = 512
# 起点用较高的门槛以排除低频嗡声；说话中用低门槛保留轻音。
START_PROBABILITY = 0.65
CONTINUE_PROBABILITY = 0.35
START_FRAMES = 2
MIN_SPEECH_SAMPLES = 5 * FRAME
PREROLL_FRAMES = 12  # 384 ms，包含检测起音前的轻音和辅音。
END_PAD_FRAMES = 4  # 保留 128 ms 句尾，避免切掉轻声。
SILENCE_HANG_FRAMES = 18  # 576 ms，保留换词、切换语种时的短暂停顿。
SOFT_CUT_PAUSE_FRAMES = 6
SOFT_MAX_SAMPLES = 9 * SAMPLE_RATE
MAX_SEGMENT_SAMPLES = 25 * SAMPLE_RATE // FRAME * FRAME  # Whisper 要求小于 30 秒。


class SileroVAD:
    def __init__(self):
        import mlx.core as mx
        from mlx_audio.vad import load

        model_dir = Path(__file__).resolve().with_name("silero-vad")
        if not (model_dir / "model.safetensors").is_file():
            raise FileNotFoundError("找不到随应用打包的 Silero VAD 权重")

        self._mx = mx
        # 小模型放在 CPU 上，避免打断另一线程在 GPU 上的转写。
        with mx.stream(mx.cpu):
            self._model = load(model_dir, strict=True)
        self._state = None
        self(np.zeros(FRAME, dtype=np.float32))  # ready 前预热并检查接口是否可用。
        self._state = None

    def __call__(self, frame):
        with self._mx.stream(self._mx.cpu):
            probability, state = self._model.feed(frame, self._state, sample_rate=SAMPLE_RATE)
            self._mx.eval(probability, state.state, state.context)
            self._state = state
            return probability.item()


class EnergyVAD:
    """旧运行时无法加载 Silero 时的兼容路径。"""

    def __init__(self):
        self._recent = deque(maxlen=3 * SAMPLE_RATE // FRAME)

    def __call__(self, frame):
        rms = float(np.sqrt(np.mean(frame * frame)))
        self._recent.append(rms)
        threshold = max(0.012, float(np.percentile(self._recent, 20)) * 2.2)
        return float(rms >= threshold)


class Segmenter:
    def __init__(self, speech_probability):
        self._speech_probability = speech_probability
        self._buffer = np.empty(0, dtype=np.float32)
        self._preroll = deque(maxlen=PREROLL_FRAMES)
        self._pending = []
        self._onset_frames = 0
        self._voiced_samples = 0
        self._silence_frames = 0
        self._segment_start = 0
        self._position = 0

    def feed(self, samples):
        """输入 float32 PCM，返回已完成的 [(start, end, audio)]。"""
        data = np.concatenate((self._buffer, samples)) if self._buffer.size else samples
        usable = len(data) // FRAME * FRAME
        self._buffer = data[usable:]
        completed = []
        for offset in range(0, usable, FRAME):
            segment = self._advance(data[offset:offset + FRAME])
            if segment is not None:
                completed.append(segment)
        return completed

    def flush(self):
        completed = []
        if self._buffer.size:
            segment = self._advance(self._buffer)
            self._buffer = np.empty(0, dtype=np.float32)
            if segment is not None:
                completed.append(segment)
        if self._pending:
            segment = self._cut()
            if segment is not None:
                completed.append(segment)
        return completed

    def _advance(self, frame):
        # 最后一帧只在检测时补零，音频长度和时间戳仍按实际采样数计算。
        window = frame if len(frame) == FRAME else np.pad(frame, (0, FRAME - len(frame)))
        probability = self._speech_probability(window)
        frame_start = self._position
        self._position += len(frame)

        if not self._pending:
            self._onset_frames = self._onset_frames + 1 if probability >= START_PROBABILITY else 0
            if self._onset_frames < START_FRAMES:
                self._preroll.append(frame)
                return None
            self._segment_start = frame_start - sum(len(part) for part in self._preroll)
            self._pending = [*self._preroll, frame]
            self._preroll.clear()
            self._voiced_samples = (self._onset_frames - 1) * FRAME + len(frame)
        else:
            self._pending.append(frame)
            if probability >= CONTINUE_PROBABILITY:
                self._voiced_samples += len(frame)
                self._silence_frames = 0
            else:
                self._silence_frames += 1

        elapsed = self._position - self._segment_start
        if (
            self._silence_frames >= SILENCE_HANG_FRAMES
            or (elapsed >= SOFT_MAX_SAMPLES and self._silence_frames >= SOFT_CUT_PAUSE_FRAMES)
            or elapsed >= MAX_SEGMENT_SAMPLES
        ):
            return self._cut()
        return None

    def _cut(self):
        frames, self._pending = self._pending, []
        voiced_samples, self._voiced_samples = self._voiced_samples, 0
        trim_frames = max(0, self._silence_frames - END_PAD_FRAMES)
        self._silence_frames = 0
        self._onset_frames = 0

        if trim_frames:
            # 只把没有送去转写的静音用于下句回补，避免重复上屏。
            self._preroll.extend(frames[-trim_frames:])
            frames = frames[:-trim_frames]
        # 回补和句尾静音不计入人声长度，孤立的敲击声无法靠静音凑够时长。
        if voiced_samples < MIN_SPEECH_SAMPLES:
            return None
        audio = np.concatenate(frames)
        start, end = self._segment_start, self._segment_start + len(audio)
        return start / SAMPLE_RATE, end / SAMPLE_RATE, audio
